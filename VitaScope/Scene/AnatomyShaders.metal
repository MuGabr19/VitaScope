#include <metal_stdlib>
#include <RealityKit/RealityKit.h>

using namespace metal;

// All anatomy meshes are authored in one shared "body" coordinate space
// (metres, Y up, facing +Z, +X = patient's left, feet at y = 0), so
// model-space positions can be compared across structures.
//
// Material constants that tissue never needs are used to pass extra data
// (the shaders set the real surface values themselves):
//   specular_scale            = clip mode / 4   (0 off, 1 axial, 2 coronal, 3 sagittal)
//   metallic_scale            = (plane + 1) / 3
//   clearcoat_roughness_scale = strength of the tissue micro-texture

namespace vs {
    constant float3 kHeart = float3(0.035, 1.285, 0.03);

    inline bool clipped(float3 p, float modeScale, float planeScale) {
        int code = int(round(modeScale * 8.0));
        if (code == 0) { return false; }
        bool reversed = code >= 4;
        int mode = reversed ? code - 4 : code;
        float plane = planeScale * 3.0 - 1.0;
        if (mode == 1) { return reversed ? p.y < plane : p.y > plane; }   // axial: remove above (below)
        if (mode == 2) { return reversed ? p.z < plane : p.z > plane; }   // coronal: remove front (back)
        return reversed ? p.x > plane : p.x < plane;                      // sagittal: remove right (left) side
    }

    // --- Noise -------------------------------------------------------------

    inline float hash31(float3 p) {
        p = fract(p * 0.1031);
        p += dot(p, p.zyx + 31.32);
        return fract((p.x + p.y) * p.z);
    }

    inline float3 hash33(float3 p) {
        p = fract(p * float3(0.1031, 0.1030, 0.0973));
        p += dot(p, p.yxz + 33.33);
        return fract((p.xxy + p.yxx) * p.zyx);
    }

    /// Smooth value noise in [0, 1].
    inline float vnoise(float3 p) {
        float3 i = floor(p);
        float3 f = fract(p);
        float3 u = f * f * (3.0 - 2.0 * f);
        float a = hash31(i);
        float b = hash31(i + float3(1, 0, 0));
        float c = hash31(i + float3(0, 1, 0));
        float d = hash31(i + float3(1, 1, 0));
        float e = hash31(i + float3(0, 0, 1));
        float f1 = hash31(i + float3(1, 0, 1));
        float g = hash31(i + float3(0, 1, 1));
        float h = hash31(i + float3(1, 1, 1));
        return mix(mix(mix(a, b, u.x), mix(c, d, u.x), u.y),
                   mix(mix(e, f1, u.x), mix(g, h, u.x), u.y), u.z);
    }

    /// Three-octave fractal noise in [0, 1].
    inline float fbm(float3 p) {
        return 0.5 * vnoise(p) + 0.3 * vnoise(p * 2.03 + 17.1) + 0.2 * vnoise(p * 4.01 + 31.7);
    }

    /// Cellular noise: x = distance to the nearest feature point, y = to the second nearest,
    /// z = random value of the nearest cell (for per-nodule variation).
    inline float3 worley(float3 p) {
        float3 i = floor(p);
        float3 f = fract(p);
        float d1 = 8.0, d2 = 8.0, id = 0.0;
        for (int z = -1; z <= 1; z++) {
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    float3 g = float3(x, y, z);
                    float3 o = hash33(i + g);
                    float3 r = g + o - f;
                    float d = dot(r, r);
                    if (d < d1) { d2 = d1; d1 = d; id = o.x; }
                    else if (d < d2) { d2 = d; }
                }
            }
        }
        return float3(sqrt(d1), sqrt(d2), id);
    }

    inline void finish(realitykit::surface_parameters params, half3 base, half3 emissive, float roughness) {
        auto mc = params.material_constants();
        params.surface().set_base_color(base);
        params.surface().set_emissive_color(emissive);
        params.surface().set_roughness(half(roughness));
        params.surface().set_metallic(half(0.0));
        params.surface().set_specular(half(0.5));
        params.surface().set_clearcoat(half(mc.clearcoat_scale()));
        params.surface().set_clearcoat_roughness(half(0.14));
        params.surface().set_opacity(half(mc.opacity_scale()));
    }
}

namespace vs {
    /// Tangent-space normal from a model-space height gradient (bump mapping without textures).
    /// Skipped where the mesh has no tangent frame.
    inline void bump(realitykit::surface_parameters params, float3 grad, float strength) {
        float3 T = params.geometry().tangent();
        float3 B = params.geometry().bitangent();
        if (dot(T, T) < 0.25 || dot(B, B) < 0.25 || strength <= 0.0) { return; }
        T = normalize(T);
        B = normalize(B);
        float3 n = float3(-dot(grad, T) * strength, -dot(grad, B) * strength, 1.0);
        params.surface().set_normal(normalize(n));
    }

    /// Gradient of single-octave value noise at frequency f (finite differences, model space).
    inline float3 noiseGrad(float3 p, float3 f) {
        float e = 0.35;
        float3 q = p * f;
        float h = vnoise(q);
        return float3(vnoise(q + float3(e, 0, 0)) - h, vnoise(q + float3(0, e, 0)) - h, vnoise(q + float3(0, 0, e)) - h) / e;
    }

    /// Thin branching lines (small surface vessels): 1 on a line, 0 elsewhere.
    inline float veins(float3 p, float scale, float width) {
        float a = abs(vnoise(p * scale) - 0.5);
        float b = abs(vnoise(p * scale * 2.3 + 11.7) - 0.5);
        return max(1.0 - smoothstep(0.0, width, a), 0.6 * (1.0 - smoothstep(0.0, width * 0.7, b)));
    }

    /// Surface detail of real tissue, by pattern id (see Tissue.pattern). Returns the new base colour,
    /// adjusts roughness and sets a bump normal. `amt` 0…0.9 scales the effect.
    inline half3 tissueDetail(realitykit::surface_parameters params, int pattern, float amt, float3 p,
                              half3 b, thread float &roughness, thread float &sss) {
        float3 grad = float3(0.0);
        float bumpStrength = 0.0;
        switch (pattern) {
        case 1: { // Liver: glossy capsule over fine hexagonal lobules, slightly mottled.
            float3 w = worley(p * 380.0);
            float edge = 1.0 - smoothstep(0.03, 0.12, w.y - w.x);
            b = b * half(1.0 - 0.16 * edge * amt) * half(0.93 + 0.14 * fbm(p * 55.0));
            grad = noiseGrad(p, float3(320.0));
            bumpStrength = 0.06 * amt;
            sss = 0.10;
            break;
        }
        case 2: { // Solid organ (kidney, spleen, glands): smooth capsule, subtle mottling.
            b = b * half(0.9 + 0.2 * fbm(p * 90.0)) * half(0.97 + 0.06 * vnoise(p * 700.0));
            grad = noiseGrad(p, float3(220.0));
            bumpStrength = 0.04 * amt;
            sss = 0.12;
            break;
        }
        case 3: { // Pancreas: soft, lobulated, pale pink-tan.
            float3 w = worley(p * 170.0);
            float dome = smoothstep(0.0, 0.5, w.y - w.x);
            b = b * half(0.78 + 0.3 * dome);
            grad = noiseGrad(p, float3(170.0));
            bumpStrength = 0.18 * amt;
            roughness += 0.1;
            sss = 0.12;
            break;
        }
        case 4: { // Skeletal muscle: parallel fibres and fascicles under a thin shiny fascia.
            float fib = vnoise(p * float3(900.0, 45.0, 900.0));
            float fasc = vnoise(p * float3(160.0, 12.0, 160.0));
            b = b * half(0.8 + 0.22 * fib * amt + 0.18 * fasc);
            grad = noiseGrad(p, float3(700.0, 40.0, 700.0));
            bumpStrength = 0.1 * amt;
            sss = 0.14;
            break;
        }
        case 5: { // Heart: myocardium with yellow epicardial fat along the base and the grooves.
            float n = fbm(p * 70.0);
            b = b * half(0.86 + 0.2 * n);
            // Fat lies mainly along the atrioventricular groove at the base; soft-edged, not blotches.
            float base = smoothstep(kHeart.y + 0.005, kHeart.y + 0.04, p.y);
            float soft = smoothstep(0.45, 0.75, fbm(p * 30.0 + 3.1));
            float fat = base * soft * amt * 0.9;
            half3 fatColor = half3(0.88, 0.74, 0.46) * half(0.92 + 0.12 * vnoise(p * 300.0));
            b = mix(b, fatColor, half(clamp(fat, 0.0, 0.6)));
            grad = noiseGrad(p, float3(260.0)) * (0.4 + fat * 1.6);
            bumpStrength = 0.1 * amt;
            sss = 0.16;
            break;
        }
        case 6: { // Lung: pink-grey pleura, polygonal lobules outlined in grey, black carbon specks.
            float3 w = worley(p * 120.0);
            float edge = 1.0 - smoothstep(0.02, 0.08, w.y - w.x);
            half3 grey = half3(0.42, 0.36, 0.40);
            b = b * half(0.88 + 0.2 * fbm(p * 70.0));
            b = mix(b, grey, half(edge * 0.45 * amt));
            float specks = smoothstep(0.8, 0.9, vnoise(p * 520.0)) * smoothstep(0.4, 0.7, fbm(p * 40.0));
            b = mix(b, half3(0.12, 0.10, 0.11), half(specks * 0.7 * amt));
            grad = noiseGrad(p, float3(650.0));
            bumpStrength = 0.05 * amt;
            sss = 0.18;
            break;
        }
        case 7: { // Bone: ivory cortex with fine pores and faint yellowing.
            b = b * half(0.9 + 0.16 * fbm(p * 50.0));
            float pores = smoothstep(0.76, 0.86, vnoise(p * 900.0));
            b = b * half(1.0 - 0.25 * pores * amt);
            grad = noiseGrad(p, float3(900.0));
            bumpStrength = 0.07 * amt;
            roughness = max(roughness, 0.65);
            sss = 0.04;
            break;
        }
        case 8: { // Brain: glistening pia with small surface vessels.
            b = b * half(0.9 + 0.16 * fbm(p * 80.0));
            float v = veins(p, 32.0, 0.016);
            b = mix(b, half3(0.52, 0.12, 0.16), half(v * 0.6 * amt));
            grad = noiseGrad(p, float3(140.0));
            bumpStrength = 0.06 * amt;
            sss = 0.16;
            break;
        }
        case 9: { // Stomach and bowel: shiny serosa with fine branching vessels.
            b = b * half(0.9 + 0.16 * fbm(p * 60.0));
            float v = veins(p, 45.0, 0.014);
            b = mix(b, half3(0.62, 0.16, 0.16), half(v * 0.55 * amt));
            grad = noiseGrad(p, float3(200.0));
            bumpStrength = 0.05 * amt;
            sss = 0.16;
            break;
        }
        case 10: { // Vessel wall: smooth, faintly streaked adventitia.
            b = b * half(0.92 + 0.12 * vnoise(p * float3(300.0, 60.0, 300.0)));
            sss = 0.12;
            break;
        }
        case 11: { // Tumour / node: firm grey-white to tan, lobulated, with haemorrhage and necrosis.
            float n = fbm(p * 140.0);
            b = mix(b, half3(0.80, 0.70, 0.56), half(0.35 * n));
            float hem = smoothstep(0.72, 0.82, vnoise(p * 210.0));
            b = mix(b, half3(0.45, 0.08, 0.10), half(hem * 0.6 * amt));
            float nec = smoothstep(0.7, 0.8, vnoise(p * 90.0 + 5.0));
            b = mix(b, half3(0.86, 0.80, 0.42), half(nec * 0.4 * amt));
            grad = noiseGrad(p, float3(160.0));
            bumpStrength = 0.2 * amt;
            roughness += 0.12;
            sss = 0.08;
            break;
        }
        case 12: { // Cartilage, tendon, valve: pearly, finely streaked collagen.
            b = b * half(0.93 + 0.1 * vnoise(p * float3(600.0, 50.0, 600.0)));
            grad = noiseGrad(p, float3(600.0, 50.0, 600.0));
            bumpStrength = 0.04 * amt;
            sss = 0.1;
            break;
        }
        case 13: { // Nerve: glossy yellow-white bundles of fascicles.
            b = b * half(0.88 + 0.18 * vnoise(p * float3(500.0, 30.0, 500.0)));
            sss = 0.1;
            break;
        }
        case 14: { // Thrombus / clot: dark red, glossy, with pale fibrin bands.
            float bands = smoothstep(0.7, 0.95, 0.5 + 0.5 * sin(p.y * 900.0 + vnoise(p * 200.0) * 4.0));
            b = mix(b, half3(0.62, 0.30, 0.28), half(bands * 0.4 * amt));
            grad = noiseGrad(p, float3(300.0));
            bumpStrength = 0.08 * amt;
            break;
        }
        case 15: { // Plaque / stone: gritty, faceted, chalky.
            float3 w = worley(p * 300.0);
            b = b * half(0.75 + 0.35 * smoothstep(0.0, 0.5, w.y - w.x));
            grad = noiseGrad(p, float3(500.0));
            bumpStrength = 0.25 * amt;
            roughness = max(roughness, 0.7);
            break;
        }
        default:
            break;
        }
        bump(params, grad, bumpStrength);
        return b;
    }
}

// Generic tissue. custom_parameter: x = pulse waves per second (0 = still),
// y = kind (0 plain, 1 arterial flow, 2 venous flow, 3 inflamed/hyperaemic, 4 dimmed/occluded, 5 glass,
// 6 signal: a structure lit by a passing wave, flickering like electrical activity, 7 highlighted),
// z = 1 in MRI (unlit) mode. clearcoat_roughness_scale = pattern id + strength (see vs::tissueDetail).
[[visible]]
void vsTissue(realitykit::surface_parameters params)
{
    float3 p = params.geometry().model_position();
    auto mc = params.material_constants();
    if (vs::clipped(p, float(mc.specular_scale()), float(mc.metallic_scale()))) {
        discard_fragment();
    }

    float4 custom = params.uniforms().custom_parameter();
    float rate = custom.x;
    int kind = int(round(custom.y));
    bool mri = custom.z > 0.5;
    float t = params.uniforms().time();

    half3 base = half3(mc.base_color_tint());
    half3 emissive = half3(mc.emissive_color());
    float roughness = float(mc.roughness_scale());
    float sss = 0.0;

    float code = float(mc.clearcoat_roughness_scale());
    int pattern = int(floor(code + 0.001));
    if (code > 0.001 && !mri) {
        float amt = code - float(pattern);
        base = vs::tissueDetail(params, pattern, amt, p, base, roughness, sss);
    }

    if (kind == 1 || kind == 2) {
        float d = distance(p, vs::kHeart);
        float direction = (kind == 1) ? -1.0 : 1.0;      // arteries: outward, veins: inward
        float phase = fract(d * 4.0 + direction * t * rate);
        float band = pow(0.5 + 0.5 * cos(phase * 6.2831853), 8.0);
        float strength = (kind == 1) ? 0.45 : 0.25;
        base = base * half(0.9 + 0.2 * band);
        emissive = emissive + base * half(strength * band);
    } else if (kind == 3) {
        // Inflamed / congested: reddened, swollen-looking, no artificial glow.
        base = mix(base, half3(0.72, 0.14, 0.12), half(0.35));
        roughness = max(roughness - 0.1, 0.12);
    } else if (kind == 7) {
        // Story emphasis: a soft teal breath on top of the real colour.
        float pulse = 0.5 + 0.5 * sin(t * 3.0);
        emissive = emissive * half(0.18 + 0.32 * pulse);
    } else if (kind == 4) {
        // Blocked vessel: still complete, but full of dark, stagnant blood and no flow.
        base = mix(base, half3(0.28, 0.06, 0.10), half(0.65)) * half(0.85);
        emissive = half3(0.0);
    } else if (kind == 6) {
        // Flickering crackle drifting over the surface, so the lit structure reads as active, not just tinted.
        float crackle = vs::vnoise(p * 90.0 + float3(0.0, t * 2.5, t * 1.7));
        float flicker = 0.75 + 0.25 * sin(t * 23.0 + p.y * 400.0);
        half3 sig = half3(1.0, 0.78, 0.25);
        base = mix(base, sig, half(0.55));
        emissive = sig * half((0.9 + 1.4 * crackle) * flicker);
    }

    float ndv = dot(normalize(params.geometry().normal()), normalize(params.geometry().view_direction()));
    float facing = abs(ndv);
    // Inner lining of the heart chambers (surfaces of the myocardium facing into the heart): blood
    // fills the chamber, so an opened heart shows it surging with each beat, bright on the left side and
    // dark on the right. Only visible when the heart is opened (open view, cross-section).
    bool clipOn = int(round(float(mc.specular_scale()) * 8.0)) != 0;
    if (pattern == 5 && clipOn && !mri) {
        float3 toCentre = vs::kHeart - p;
        float inward = dot(normalize(params.geometry().normal()), normalize(toCentre));
        if (inward > 0.35 && length(toCentre) < 0.055) {
            bool venous = p.x < vs::kHeart.x - 0.004;
            float beats = max(rate, 0.6);
            float phase = fract(t * beats);
            float surge = smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.12, 0.55, phase));
            float swirl = vs::fbm(p * 110.0 + float3(t * 0.5, -t * beats * 0.8, t * 0.35));
            half3 dark = venous ? half3(0.24, 0.02, 0.06) : half3(0.42, 0.02, 0.03);
            half3 bright = venous ? half3(0.45, 0.06, 0.12) : half3(0.85, 0.07, 0.06);
            float k = smoothstep(0.35, 0.6, inward);
            base = mix(base, mix(dark, bright, half(clamp(0.3 + 0.5 * swirl + 0.3 * surge, 0.0, 1.0))), half(k));
            emissive = emissive + base * half(0.1 * k * (0.5 + surge));
            roughness = mix(roughness, 0.1, k);
            sss = sss * (1.0 - k);
        }
    }
    if (ndv < 0.0 && int(round(float(mc.specular_scale()) * 8.0)) != 0) {
        if ((pattern == 5 || pattern == 10) && !mri) {
            // Opened heart chamber or vessel: the lumen full of blood, moving. Bright oxygenated blood in the
            // left heart and arteries, dark venous blood in the right heart and veins; it surges with each
            // beat (rate = beats per second) and streams through the lumen.
            bool venous = pattern == 10 ? (mc.base_color_tint().b > mc.base_color_tint().r * 0.8)
                                        : (p.x < vs::kHeart.x - 0.004);
            float beats = max(rate, 0.6);
            float phase = fract(t * beats);
            float surge = smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.12, 0.55, phase));
            float d = distance(p, vs::kHeart);
            float stream = vs::vnoise(float3(p.x * 160.0, p.y * 160.0 + (venous ? 1.0 : -1.0) * t * beats * 3.0, p.z * 160.0) + d * 40.0);
            float swirl = vs::fbm(p * 90.0 + float3(t * 0.4, -t * beats * 0.6, t * 0.3));
            half3 dark = venous ? half3(0.22, 0.02, 0.06) : half3(0.40, 0.02, 0.03);
            half3 bright = venous ? half3(0.42, 0.06, 0.12) : half3(0.80, 0.06, 0.06);
            base = mix(dark, bright, half(clamp(0.25 + 0.45 * stream + 0.3 * swirl * (0.6 + 0.8 * surge), 0.0, 1.0)));
            emissive = base * half(0.08 + 0.12 * surge);
            roughness = 0.12;                 // a wet, glossy pool
            sss = 0.0;
        } else {
            // Inside of a structure opened by a cross-section or dissection plane: the cut surface, darker
            // and matte rather than a lit outer skin seen from behind.
            base = base * half(0.5);
            roughness = 0.9;
            sss = 0.0;
            emissive = emissive * half(0.3);
        }
    }
    if (!mri && sss > 0.0) {
        // Light scattered under the surface of living tissue: a warm, translucent edge instead of plastic.
        float edge = pow(1.0 - facing, 2.2);
        emissive = emissive + base * half3(1.0, 0.42, 0.36) * half(sss * (0.35 + edge));
    }
    if (mri) {
        base = base + emissive * half(0.6);
    }
    vs::finish(params, base, emissive, roughness);
    if (kind == 5) {
        // Glass host: see-through where it faces the viewer, a coloured rim at the edges.
        float rim = pow(1.0 - facing, 1.6);
        params.surface().set_opacity(half(mc.opacity_scale() * (0.1 + 0.75 * rim)));
    } else if (kind == 8) {
        // Vessel with its flow shown: the wall stays visible (solid at the edges) with the blood seen inside.
        float rim = pow(1.0 - facing, 1.4);
        params.surface().set_opacity(half(mc.opacity_scale() * (0.35 + 0.6 * rim)));
    }
}

// Tissue carrying a lesion. custom_parameter: xyz = lesion centre (model space),
// w = kind * 10 + radius (radius in metres, < 10). Each kind draws its own
// pathology; the material's emissive colour is the kind's accent colour.
[[visible]]
void vsLesion(realitykit::surface_parameters params)
{
    float3 p = params.geometry().model_position();
    auto mc = params.material_constants();
    if (vs::clipped(p, float(mc.specular_scale()), float(mc.metallic_scale()))) {
        discard_fragment();
    }

    float4 c = params.uniforms().custom_parameter();
    float kindF = floor(c.w / 10.0);
    int kind = int(kindF);
    float radius = max(c.w - kindF * 10.0, 0.001);
    float t = params.uniforms().time();

    half3 healthy = half3(mc.base_color_tint());
    half3 accent = half3(mc.emissive_color());
    float roughness = float(mc.roughness_scale());

    // Organic, irregular lesion border.
    float d = distance(p, c.xyz);
    // Most of the organ lies outside the lesion: shade it as healthy tissue without the costly noise.
    if (d > radius * (kind == 9 ? 2.6 : 1.4)) {
        vs::finish(params, healthy, half3(0.0), roughness);
        return;
    }
    float wobble = (vs::fbm(p * 70.0) - 0.5) * radius * 0.45;
    float dn = (d + wobble) / radius;                 // 0 at the centre, 1 at the border
    float mask = 1.0 - smoothstep(0.7, 1.0, dn);

    half3 lesion = accent;
    half3 glow = half3(0.0);
    float amount = mask;

    if (kind == 0) {
        // Infarct: pale, yellow-tan necrotic core with a dark hyperaemic rim.
        float rim = smoothstep(0.45, 0.8, dn) * (1.0 - smoothstep(0.8, 1.0, dn));
        float mott = vs::fbm(p * 220.0);
        half3 core = mix(half3(0.80, 0.66, 0.48), half3(0.66, 0.48, 0.36), half(mott));
        lesion = mix(core, half3(0.42, 0.02, 0.06), half(rim));
        glow = accent * half(0.04 + 0.08 * rim);
    } else if (kind == 1) {
        // Consolidation: firm, mottled red-grey hepatisation with exudate.
        float n = vs::fbm(p * 160.0);
        half3 red = half3(0.58, 0.14, 0.14);
        half3 grey = half3(0.60, 0.55, 0.52);
        lesion = mix(red, grey, half(smoothstep(0.35, 0.7, n)));
        float spots = smoothstep(0.72, 0.8, vs::vnoise(p * 420.0));
        lesion = mix(lesion, half3(0.93, 0.83, 0.55), half(spots * 0.7));
        glow = accent * half(0.03);
    } else if (kind == 2) {
        // Oedema / congestion: swollen, waterlogged tissue.
        float n = vs::fbm(p * 140.0 + float3(0, t * 0.15, 0));
        lesion = mix(healthy, half3(0.42, 0.58, 0.86), half(0.55 + 0.25 * n));
        glow = accent * half(0.03 + 0.02 * n);
        roughness = 0.15;
    } else if (kind == 3) {
        // Emphysema: alveolar walls destroyed into dark air spaces of varying size.
        float3 w = vs::worley(p * 160.0);
        float hole = 1.0 - smoothstep(0.18, 0.42 + 0.2 * (1.0 - dn), w.x);
        lesion = mix(half3(0.80, 0.68, 0.70), half3(0.10, 0.07, 0.10), half(hole));
        glow = half3(0.0);
    } else if (kind == 4) {
        // Cirrhosis: dense, small regenerative nodules (tan-brown, some bile-stained) separated by
        // thin, slightly paler fibrous bands; matte and shaded so each nodule reads as a dome.
        float3 warp = float3(vs::vnoise(p * 70.0), vs::vnoise(p * 70.0 + 7.3), vs::vnoise(p * 70.0 + 13.1)) - 0.5;
        float3 w = vs::worley(p * 210.0 + warp * 1.1);
        float edge = w.y - w.x;
        float septum = 1.0 - smoothstep(0.02, 0.09, edge);
        half3 tan = half3(0.50, 0.30, 0.17);
        half3 bile = half3(0.47, 0.38, 0.17);
        half3 nodule = mix(tan, bile, half(smoothstep(0.6, 1.0, w.z) * 0.8));
        nodule = nodule * half(0.72 + 0.34 * smoothstep(0.0, 0.45, edge));
        nodule = nodule * half(0.9 + 0.2 * vs::vnoise(p * 600.0));
        lesion = mix(nodule, half3(0.56, 0.46, 0.38), half(septum * 0.45));
        lesion = mix(healthy, lesion, half(smoothstep(0.0, 0.25, 1.0 - dn) * 0.4 + 0.6));
        glow = half3(0.0);
        roughness = 0.62;
    } else if (kind == 5) {
        // Ischaemic stroke: dark infarct core inside a lighter penumbra.
        float core = 1.0 - smoothstep(0.35, 0.55, dn);
        half3 penumbra = half3(0.62, 0.42, 0.78);
        lesion = mix(penumbra, half3(0.30, 0.16, 0.38), half(core));
        float breathe = 0.5 + 0.5 * sin(t * 2.2);
        glow = accent * half(0.04 * (1.0 - core) * (0.8 + 0.2 * breathe));
    } else if (kind == 6) {
        // Haemorrhage: dark clotted blood with a pale oedematous rim.
        float rim = smoothstep(0.55, 0.85, dn);
        lesion = mix(half3(0.30, 0.02, 0.04), half3(0.86, 0.72, 0.68), half(rim));
        glow = accent * half(0.04 * (1.0 - rim));
    } else if (kind == 7) {
        // Tumour: grey-white lobulated mass with spiculated margins and a necrotic centre.
        float lobes = vs::fbm(p * 90.0);
        float spic = vs::fbm(p * 400.0);
        float inside = 1.0 - smoothstep(0.55, 0.95, dn + (lobes - 0.5) * 0.6 - spic * 0.15);
        half3 tumour = mix(half3(0.82, 0.78, 0.74), half3(0.70, 0.64, 0.62), half(lobes));
        tumour = mix(tumour, half3(0.78, 0.70, 0.40), half(1.0 - smoothstep(0.0, 0.3, dn)));
        lesion = tumour;
        amount = inside;
        glow = half3(0.0);
    } else if (kind == 9) {
        // Effusion: fluid layering at the lowest point of the cavity (gravity-dependent level).
        float level = c.y + radius * 0.55;
        float horiz = length(p.xz - c.xz) / (radius * 2.2);
        float below = smoothstep(level + 0.003, level - 0.003, p.y);
        float meniscus = 1.0 - smoothstep(0.0, 0.004, abs(p.y - level));
        amount = below * (1.0 - smoothstep(0.8, 1.0, horiz));
        float ripple = 0.5 + 0.5 * sin(p.x * 400.0 + t * 1.5) * sin(p.z * 380.0 - t * 1.1);
        lesion = mix(half3(0.30, 0.48, 0.80), half3(0.45, 0.62, 0.90), half(ripple * 0.4));
        glow = accent * half(0.03 + 0.1 * meniscus);
        roughness = 0.08;
    } else {
        // Acute inflammation: hyperaemic, swollen, slowly throbbing.
        float n = vs::fbm(p * 150.0);
        lesion = mix(half3(0.80, 0.16, 0.10), half3(0.95, 0.45, 0.30), half(n));
        glow = accent * half(0.04);
    }

    float k = clamp(amount, 0.0, 1.0);
    half3 outBase = mix(healthy, lesion, half(k));
    half3 outEmissive = glow * half(k);
    vs::finish(params, outBase, outEmissive, roughness);
}

// --- Skin -----------------------------------------------------------------
// custom_parameter: x = adiposity (−0.3 thin … 1.2 morbidly obese), y = ascites 0…1,
// z = left-leg oedema 0…1, w = right-leg oedema 0…1 (+10 for a female fat distribution).

namespace vs {
    inline float band(float y, float lo, float hi, float soft) {
        return smoothstep(lo - soft, lo + soft, y) * (1.0 - smoothstep(hi - soft, hi + soft, y));
    }
}

[[visible]]
void vsSkinShape(realitykit::geometry_parameters params)
{
    float4 c = params.uniforms().custom_parameter();
    float3 p = params.geometry().model_position();
    float3 n = normalize(params.geometry().normal());

    float fat = c.x;
    float ascites = c.y;
    bool female = c.w >= 5.0;
    float edemaR = c.w - (female ? 10.0 : 0.0);
    float edemaL = c.z;
    float ax = abs(p.x);

    // Regions (body is ~1.74 m tall; arms hang at |x| > ~0.21).
    float limb = smoothstep(0.19, 0.23, ax);
    float trunk = vs::band(p.y, 0.86, 1.42, 0.05) * (1.0 - limb);
    float belly = exp(-pow((p.y - 1.03) / 0.11, 2.0)) * (1.0 - limb);
    float hips = vs::band(p.y, 0.78, 0.98, 0.05) * (1.0 - limb);
    float thighs = vs::band(p.y, 0.48, 0.86, 0.05);
    float calves = vs::band(p.y, 0.08, 0.48, 0.04);
    float upperArm = vs::band(p.y, 1.10, 1.42, 0.05) * limb;
    float forearm = vs::band(p.y, 0.80, 1.10, 0.05) * limb;
    float face = vs::band(p.y, 1.50, 1.66, 0.03) * (1.0 - limb);
    float front = smoothstep(-0.2, 0.6, n.z);

    // Fat distribution: android (abdominal) for males, gynoid (hips/thighs) for females.
    float abdomenFat = female ? 0.045 : 0.075;
    float hipFat = female ? 0.055 : 0.03;
    float thighFat = female ? 0.04 : 0.028;
    float offset = fat * (0.035 * trunk + abdomenFat * belly * (0.4 + 0.6 * front) + hipFat * hips
                          + thighFat * thighs + 0.022 * upperArm + 0.01 * forearm + 0.012 * calves + 0.01 * face);

    // Ascites distends the abdomen forward and to the flanks.
    offset += ascites * 0.07 * belly * (0.35 + 0.65 * front);

    // Pitting oedema of the lower legs (ankles most).
    float ankle = vs::band(p.y, 0.04, 0.42, 0.04) * (1.0 - smoothstep(0.08, 0.42, p.y) * 0.5);
    float legEdema = p.x < 0.0 ? edemaR : edemaL;
    offset += legEdema * 0.018 * ankle;

    params.geometry().set_model_position_offset(n * max(offset, -0.012));
}

// Flow inside a vessel / duct / nerve, on a translucent sheath around it. uv0.x = metres along the
// path, uv0.y = around. custom_parameter: x = pulses per metre, y = speed (m/s), z = 1 for sharp
// electrical spikes, w = path length. Pulses have a bright front and a fading tail, with faint
// streaming lines, so it reads as blood (or a signal) moving, not as objects.
[[visible]]
void vsFlow(realitykit::surface_parameters params)
{
    auto mc = params.material_constants();
    float4 c = params.uniforms().custom_parameter();
    float2 uv = params.geometry().uv0();
    float t = params.uniforms().time();
    float x = (uv.x - t * c.y) * c.x;
    float ph = fract(x);
    bool sharp = c.z > 0.5;
    float pulse = sharp
        ? smoothstep(0.0, 0.03, ph) * (1.0 - smoothstep(0.03, 0.22, ph))
        : smoothstep(0.0, 0.1, ph) * (1.0 - smoothstep(0.1, 0.75, ph));
    float streak = 0.5 + 0.5 * sin(uv.y * 6.2831853 * 3.0 + (uv.x - t * c.y * 1.3) * 900.0);
    float ends = smoothstep(0.0, 0.012, uv.x) * (1.0 - smoothstep(c.w - 0.012, c.w, uv.x));
    float facing = abs(dot(normalize(params.geometry().normal()), normalize(params.geometry().view_direction())));
    float rim = 0.55 + 0.45 * (1.0 - facing);
    half3 col = half3(mc.base_color_tint());
    float glow = sharp ? 0.4 + 2.2 * pulse : 0.3 + 1.0 * pulse;
    params.surface().set_base_color(col * half(glow));
    params.surface().set_emissive_color(col * half(glow * 0.6));
    float base = sharp ? 0.0 : 0.16;
    params.surface().set_opacity(half(clamp((base + 0.6 * pulse) * (0.8 + 0.2 * streak) * rim * ends, 0.0, 1.0)));
}

// Dilates a structure in place by pushing its wall out along the normals, instead of scaling the whole
// part about its centre (which moved long vessels out of the body). custom_parameter.w packs
// |w| = floor(centreY * 1000) + amount * 10 (amount in metres < 0.1); centreY 0 = the whole length,
// otherwise a fusiform bulge around that height. w < 0: lumpy, tortuous varicosities.
[[visible]]
void vsInflate(realitykit::geometry_parameters params)
{
    float w = params.uniforms().custom_parameter().w;
    bool nodular = w < 0.0;
    w = abs(w);
    float centreY = floor(w) / 1000.0;
    float amount = fract(w) / 10.0;
    float3 p = params.geometry().model_position();
    float3 n = normalize(params.geometry().normal());
    float profile = 1.0;
    if (centreY > 0.0) {
        float d = (p.y - centreY) / 0.05;
        profile = exp(-d * d * 1.4);
    }
    if (nodular) {
        // Clusters of bulges along the vein, each twisting a little sideways.
        float lumps = vs::vnoise(p * float3(55.0, 26.0, 55.0));
        profile *= 0.2 + 1.9 * lumps * lumps;
    }
    params.geometry().set_model_position_offset(n * amount * profile);
}

// Reshapes the diseased part of an organ itself (not just its colour). Same custom_parameter as
// vsLesion: xyz = lesion centre, w = kind * 10 + radius. Offsets are in metres along the normal.
[[visible]]
void vsLesionShape(realitykit::geometry_parameters params)
{
    float4 c = params.uniforms().custom_parameter();
    float kindF = floor(c.w / 10.0);
    int kind = int(kindF);
    float radius = max(c.w - kindF * 10.0, 0.001);
    float3 p = params.geometry().model_position();
    float3 n = normalize(params.geometry().normal());
    float dn = distance(p, c.xyz) / radius;
    float mask = 1.0 - smoothstep(0.55, 1.05, dn);
    if (mask <= 0.0) { return; }
    float off = 0.0;
    if (kind == 4) {
        // Cirrhosis: raised regenerative nodules with sunken fibrous septa (a hobnail surface).
        float3 w = vs::worley(p * 140.0);
        float dome = smoothstep(0.0, 0.45, w.y - w.x);
        off = (dome * 0.0016 - 0.0007) * mask;
    } else if (kind == 8 || kind == 1 || kind == 2) {
        // Inflamed, infected or oedematous tissue swells.
        float swell = kind == 2 ? 0.0028 : 0.0022;
        off = swell * mask * (0.75 + 0.5 * vs::vnoise(p * 70.0));
    } else if (kind == 0) {
        // Infarcted wall thins and sinks.
        off = -0.0016 * mask;
    } else if (kind == 3) {
        // Emphysema: a puffy, over-inflated lobe pitted by destroyed air spaces.
        float3 w = vs::worley(p * 90.0);
        off = (0.0012 - 0.0022 * (1.0 - smoothstep(0.0, 0.35, w.x))) * mask;
    } else if (kind == 6) {
        off = 0.0015 * mask;
    } else if (kind == 7) {
        // Infiltrating tumour: an irregular, knobbly bulge.
        off = (0.0035 * exp(-dn * dn * 2.5)) * (0.6 + 0.8 * vs::fbm(p * 90.0)) * mask;
    }
    params.geometry().set_model_position_offset(n * off);
}

// Skin surface. The tint (jaundice, cyanosis, pallor) is computed on the CPU into the base colour.
[[visible]]
void vsSkin(realitykit::surface_parameters params)
{
    float3 p = params.geometry().model_position();
    auto mc = params.material_constants();
    if (vs::clipped(p, float(mc.specular_scale()), float(mc.metallic_scale()))) {
        discard_fragment();
    }
    half3 base = half3(mc.base_color_tint());
    float n = vs::vnoise(p * 220.0);
    base = base * half(0.96 + 0.08 * n);
    // X-ray style: nearly clear where the skin faces the viewer, a soft silhouette at grazing angles.
    // The smoothstep keeps the sculpted relief (and mesh facets) from showing as patches; the far wall
    // seen through the body (back faces, e.g. inside the head) is faded so the face doesn't read as a dark mask.
    float ndv = dot(normalize(params.geometry().normal()), normalize(params.geometry().view_direction()));
    float rim = smoothstep(0.45, 1.0, 1.0 - abs(ndv));
    float back = ndv < 0.0 ? 0.22 : 1.0;
    // Partly self-lit so the silhouette reads as a soft warm glow rather than a dark shadow on the dark backdrop.
    half3 glow = base * half(0.22 + 0.5 * rim) + half3(mc.emissive_color());
    vs::finish(params, base * half(0.75), glow, 0.85);
    params.surface().set_opacity(half(mc.opacity_scale() * (0.1 + 0.75 * rim) * back));
}
