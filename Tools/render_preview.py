import bpy, json, sys, math, os
from mathutils import Vector
A='/home/user/VitaScope/VitaScope/Resources/Anatomy'
OUT=sys.argv[1]; layers=sys.argv[2].split(','); cam=sys.argv[3]
man=json.load(open(A+'/manifest.json'))['structures']
COL={'skin':(0.91,0.75,0.63,0.12),'muscle':(0.62,0.16,0.14,1),'tendon':(0.85,0.8,0.7,1),'diaphragm':(0.6,0.2,0.18,1),
 'bone':(0.92,0.89,0.8,1),'cartilage':(0.7,0.82,0.85,1),'tooth':(1,1,0.95,1),'heartMuscle':(0.62,0.1,0.12,1),'atrium':(0.72,0.25,0.28,1),
 'valve':(0.9,0.85,0.7,1),'lung':(0.92,0.58,0.62,0.6),'airway':(0.85,0.82,0.74,1),'liver':(0.45,0.13,0.1,1),'kidney':(0.55,0.16,0.16,1),
 'spleen':(0.42,0.12,0.25,1),'pancreas':(0.9,0.75,0.47,1),'stomach':(0.83,0.53,0.48,1),'intestine':(0.86,0.6,0.52,1),'gland':(0.85,0.6,0.4,1),
 'organ':(0.8,0.5,0.45,1),'bladder':(0.86,0.78,0.58,1),'gallbladder':(0.22,0.5,0.24,1),'artery':(0.85,0.08,0.1,1),'coronary':(0.95,0.12,0.12,1),
 'pulmonaryArtery':(0.35,0.3,0.85,1),'vein':(0.17,0.3,0.82,1),'pulmonaryVein':(0.88,0.2,0.3,1),'nerve':(0.98,0.84,0.33,1),'brain':(0.88,0.7,0.68,1),
 'csf':(0.5,0.7,1,1),'eye':(0.95,0.95,0.95,1)}
bpy.ops.wm.read_factory_settings(use_empty=True)
mats={}
def mat(t):
    if t in mats: return mats[t]
    m=bpy.data.materials.new(t); m.use_nodes=True; b=m.node_tree.nodes['Principled BSDF']
    c=COL.get(t,(0.7,0.7,0.7,1)); b.inputs['Base Color'].default_value=(c[0]**2.2,c[1]**2.2,c[2]**2.2,1); b.inputs['Roughness'].default_value=0.45
    b.inputs['Alpha'].default_value=c[3]
    try: b.inputs['Coat Weight'].default_value=0.3
    except: pass
    mats[t]=m; return m
for L in layers:
    before=set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=f'{A}/{L}.usdz')
    for o in set(bpy.data.objects)-before:
        if o.type=='MESH':
            sid=o.name.split('.')[0]; t=man.get(sid,{}).get('tissue','organ')
            o.data.materials.clear(); o.data.materials.append(mat(t))
            for p in o.data.polygons: p.use_smooth=True
s=bpy.context.scene; s.view_settings.view_transform='Standard'; s.render.engine='CYCLES'; s.cycles.samples=48; s.cycles.use_denoising=True
s.render.resolution_x, s.render.resolution_y = (700,1300) if cam=='body' else (1000,1000)
w=s.world or bpy.data.worlds.new('w'); s.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(0.03,0.04,0.07,1); w.node_tree.nodes['Background'].inputs[1].default_value=0.6
def light(loc,e):
    d=bpy.data.lights.new('l','AREA'); d.energy=e; d.size=2; o=bpy.data.objects.new('l',d); o.location=loc; s.collection.objects.link(o)
    o.rotation_euler=(Vector((0,0,0.9))-Vector(loc)).to_track_quat('-Z','Y').to_euler()
light((1.5,-2.5,2.4),300); light((-2,-1.5,1.2),120); light((0,2.5,2),200)
cd=bpy.data.cameras.new('c'); co=bpy.data.objects.new('c',cd); s.collection.objects.link(co); s.camera=co
if cam=='body': cd.lens=50; co.location=(0,-4.6,0.9); target=(0,0,0.88)
elif cam=='chest': cd.lens=50; co.location=(0.25,-1.5,1.32); target=(0,0,1.22)
else: cd.lens=55; co.location=(0.16,-0.42,1.33); target=(0.035,-0.03,1.285)
co.rotation_euler=(Vector(target)-co.location).to_track_quat('-Z','Y').to_euler()
s.render.filepath=OUT; bpy.ops.render.render(write_still=True)
print('rendered',OUT)
