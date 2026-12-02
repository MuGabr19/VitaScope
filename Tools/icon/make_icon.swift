// Renders the VitaScope app icon (1024×1024 PNG).
// usage: swift Tools/icon/make_icon.swift <output.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)! }

let teal = rgb(51, 217, 204), blue = rgb(40, 140, 230), heartRed = rgb(255, 72, 88)

// Background: deep navy with a soft teal glow behind the lens.
cg.drawLinearGradient(gradient([rgb(12, 34, 56), rgb(3, 9, 18)], [0, 1]), start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
cg.drawRadialGradient(gradient([rgb(51, 217, 204, 0.32), rgb(51, 217, 204, 0)], [0, 1]),
                      startCenter: CGPoint(x: 512, y: 560), startRadius: 0, endCenter: CGPoint(x: 512, y: 560), endRadius: 470, options: [])

let center = CGPoint(x: 512, y: 572), radius: CGFloat = 300
let lens = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)

// Lens interior.
cg.saveGState()
cg.addPath(lens); cg.clip()
cg.drawRadialGradient(gradient([rgb(14, 52, 74), rgb(5, 18, 30)], [0, 1]), startCenter: CGPoint(x: 470, y: 650), startRadius: 0,
                      endCenter: center, endRadius: radius, options: [])
// Faint scan grid.
cg.setStrokeColor(rgb(51, 217, 204, 0.08)); cg.setLineWidth(3)
for i in stride(from: 300, through: 880, by: 48) {
    cg.move(to: CGPoint(x: CGFloat(i) - 40, y: 250)); cg.addLine(to: CGPoint(x: CGFloat(i) - 40, y: 900))
    cg.move(to: CGPoint(x: 200, y: CGFloat(i))); cg.addLine(to: CGPoint(x: 830, y: CGFloat(i)))
}
cg.strokePath()

// X-ray figure: head and torso.
let body = CGMutablePath()
body.addEllipse(in: CGRect(x: 512 - 64, y: 702, width: 128, height: 142))
body.move(to: CGPoint(x: 478, y: 700))
body.addCurve(to: CGPoint(x: 352, y: 610), control1: CGPoint(x: 470, y: 650), control2: CGPoint(x: 390, y: 640))
body.addCurve(to: CGPoint(x: 290, y: 240), control1: CGPoint(x: 312, y: 580), control2: CGPoint(x: 292, y: 470))
body.addLine(to: CGPoint(x: 734, y: 240))
body.addCurve(to: CGPoint(x: 672, y: 610), control1: CGPoint(x: 732, y: 470), control2: CGPoint(x: 712, y: 580))
body.addCurve(to: CGPoint(x: 546, y: 700), control1: CGPoint(x: 634, y: 640), control2: CGPoint(x: 554, y: 650))
body.closeSubpath()
cg.addPath(body)
cg.setFillColor(rgb(190, 240, 255, 0.16)); cg.fillPath()
cg.addPath(body)
cg.setStrokeColor(rgb(210, 248, 255, 0.55)); cg.setLineWidth(7); cg.strokePath()

// Lungs (soft) and the heart.
for (x, flip) in [(445.0, -1.0), (579.0, 1.0)] {
    let lung = CGMutablePath()
    lung.addEllipse(in: CGRect(x: x - 52 + flip * 4, y: 470, width: 104, height: 170))
    cg.addPath(lung); cg.setFillColor(rgb(51, 217, 204, 0.16)); cg.fillPath()
}
cg.setShadow(offset: .zero, blur: 40, color: heartRed)
let heart = CGMutablePath()
let hx: CGFloat = 612, hy: CGFloat = 590, hs: CGFloat = 0.8
heart.move(to: CGPoint(x: hx, y: hy - 48 * hs))
heart.addCurve(to: CGPoint(x: hx - 50 * hs, y: hy + 22 * hs), control1: CGPoint(x: hx - 36 * hs, y: hy - 22 * hs), control2: CGPoint(x: hx - 56 * hs, y: hy - 4 * hs))
heart.addCurve(to: CGPoint(x: hx, y: hy + 24 * hs), control1: CGPoint(x: hx - 44 * hs, y: hy + 52 * hs), control2: CGPoint(x: hx - 10 * hs, y: hy + 50 * hs))
heart.addCurve(to: CGPoint(x: hx + 50 * hs, y: hy + 22 * hs), control1: CGPoint(x: hx + 10 * hs, y: hy + 50 * hs), control2: CGPoint(x: hx + 44 * hs, y: hy + 52 * hs))
heart.addCurve(to: CGPoint(x: hx, y: hy - 48 * hs), control1: CGPoint(x: hx + 56 * hs, y: hy - 4 * hs), control2: CGPoint(x: hx + 36 * hs, y: hy - 22 * hs))
cg.addPath(heart); cg.setFillColor(heartRed); cg.fillPath()
cg.setShadow(offset: .zero, blur: 0, color: nil)
cg.restoreGState()

// Lens ring with glow.
cg.saveGState()
cg.setShadow(offset: .zero, blur: 60, color: teal)
cg.addPath(lens); cg.setStrokeColor(teal); cg.setLineWidth(30); cg.strokePath()
cg.restoreGState()
cg.saveGState()
cg.addPath(lens); cg.setLineWidth(30); cg.replacePathWithStrokedPath(); cg.clip()
cg.drawLinearGradient(gradient([rgb(120, 255, 236), teal, blue], [0, 0.5, 1]), start: CGPoint(x: 260, y: 860), end: CGPoint(x: 780, y: 280), options: [])
cg.restoreGState()
// Handle-free "scope" tick marks on the ring.
cg.setStrokeColor(rgb(4, 14, 24, 0.9)); cg.setLineWidth(8)
for a in stride(from: 0.0, to: 360.0, by: 30.0) {
    let r = a * .pi / 180
    cg.move(to: CGPoint(x: center.x + cos(r) * (radius - 13), y: center.y + sin(r) * (radius - 13)))
    cg.addLine(to: CGPoint(x: center.x + cos(r) * (radius + 13), y: center.y + sin(r) * (radius + 13)))
}
cg.strokePath()

// ECG trace across the lens; its QRS complex is an "M" (MuGabr).
let y0: CGFloat = 430
let ecg = CGMutablePath()
ecg.move(to: CGPoint(x: 150, y: y0))
ecg.addLine(to: CGPoint(x: 300, y: y0))
ecg.addCurve(to: CGPoint(x: 370, y: y0), control1: CGPoint(x: 318, y: y0 + 40), control2: CGPoint(x: 352, y: y0 + 40))
ecg.addLine(to: CGPoint(x: 410, y: y0))
ecg.addLine(to: CGPoint(x: 432, y: y0 - 40))
ecg.addLine(to: CGPoint(x: 466, y: y0 + 210))   // M: first stroke up
ecg.addLine(to: CGPoint(x: 512, y: y0 + 70))    // M: middle valley
ecg.addLine(to: CGPoint(x: 558, y: y0 + 210))   // M: second peak
ecg.addLine(to: CGPoint(x: 592, y: y0 - 40))
ecg.addLine(to: CGPoint(x: 616, y: y0))
ecg.addLine(to: CGPoint(x: 660, y: y0))
ecg.addCurve(to: CGPoint(x: 760, y: y0), control1: CGPoint(x: 684, y: y0 + 62), control2: CGPoint(x: 736, y: y0 + 62))
ecg.addLine(to: CGPoint(x: 874, y: y0))
cg.saveGState()
cg.setLineJoin(.round); cg.setLineCap(.round)
cg.setShadow(offset: .zero, blur: 34, color: teal)
cg.addPath(ecg); cg.setStrokeColor(rgb(255, 255, 255)); cg.setLineWidth(20); cg.strokePath()
cg.restoreGState()

// Wordmark.
let para = NSMutableParagraphStyle(); para.alignment = .center
let font = NSFont.systemFont(ofSize: 104, weight: .heavy)
let rounded = NSFont(descriptor: font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor, size: 104) ?? font
let shadow = NSShadow(); shadow.shadowBlurRadius = 24; shadow.shadowColor = NSColor(cgColor: teal)!.withAlphaComponent(0.7); shadow.shadowOffset = .zero
let text = NSMutableAttributedString(string: "Dr ", attributes: [.font: rounded, .foregroundColor: NSColor(white: 1, alpha: 0.92), .paragraphStyle: para, .kern: 2, .shadow: shadow])
text.append(NSAttributedString(string: "MuGabr", attributes: [.font: rounded, .foregroundColor: NSColor(cgColor: rgb(120, 255, 236))!, .paragraphStyle: para, .kern: 2, .shadow: shadow]))
text.draw(in: CGRect(x: 0, y: 74, width: size, height: 140))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote", out)
