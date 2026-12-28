// Draws the AirNotch icon: swift icon.swift <out.png> <pixels>
import SwiftUI
let a = CommandLine.arguments, px = Int(a[2])!
let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024); c.translateBy(x: 0, y: 1024); c.scaleBy(x: 1, y: -1) // 1024 points, y down
func rgb(_ h: Int, _ o: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: o) }
func fade(_ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) { c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
let box = CGRect(x: 100, y: 100, width: 824, height: 824) // Apple's icon grid
let tile = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: box).cgPath
// The notch: flares out of the top edge, then rounds off at the bottom.
func notch(_ w: CGFloat, _ h: CGFloat, _ flare: CGFloat, _ r: CGFloat) -> CGPath {
    let p = CGMutablePath(), l = 512 - w / 2, e = 512 + w / 2, t = box.minY, b = t + h
    p.move(to: CGPoint(x: l - flare, y: t - 2)); p.addLine(to: CGPoint(x: l - flare, y: t))
    p.addCurve(to: CGPoint(x: l, y: t + flare), control1: CGPoint(x: l - flare * 0.4, y: t), control2: CGPoint(x: l, y: t + flare * 0.4))
    p.addLine(to: CGPoint(x: l, y: b - r))
    p.addCurve(to: CGPoint(x: l + r, y: b), control1: CGPoint(x: l, y: b - r * 0.4), control2: CGPoint(x: l + r * 0.4, y: b))
    p.addLine(to: CGPoint(x: e - r, y: b))
    p.addCurve(to: CGPoint(x: e, y: b - r), control1: CGPoint(x: e - r * 0.4, y: b), control2: CGPoint(x: e, y: b - r * 0.4))
    p.addLine(to: CGPoint(x: e, y: t + flare))
    p.addCurve(to: CGPoint(x: e + flare, y: t), control1: CGPoint(x: e, y: t + flare * 0.4), control2: CGPoint(x: e + flare * 0.4, y: t))
    p.addLine(to: CGPoint(x: e + flare, y: t - 2)); p.closeSubpath(); return p
}
c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(px) / 1024), blur: 22 * CGFloat(px) / 1024, color: rgb(0, 0.3)); c.addPath(tile); c.setFillColor(rgb(0x3AA0E8)); c.fillPath(); c.restoreGState()
c.saveGState(); c.addPath(tile); c.clip()
let top = CGPoint(x: 512, y: 100), bottom = CGPoint(x: 512, y: 924)
fade([rgb(0x1E8FEA), rgb(0x6CC4FA), rgb(0xD3F0FF)], top, bottom)
let shape = notch(336, 156, 36, 70)
c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -14 * CGFloat(px) / 1024), blur: 50 * CGFloat(px) / 1024, color: rgb(0x00304F, 0.35)); c.addPath(shape); c.setFillColor(rgb(0)); c.fillPath(); c.restoreGState()
c.restoreGState()
// A thin bright rim, like the glass in the app.
c.saveGState(); c.addPath(tile); c.clip(); c.addPath(tile); c.setLineWidth(6); c.replacePathWithStrokedPath(); c.clip(); fade([rgb(0xFFFFFF, 0.55), rgb(0xFFFFFF, 0.1), rgb(0xFFFFFF, 0.5)], top, bottom); c.restoreGState()
c.saveGState(); c.addPath(tile); c.clip(); c.addPath(shape); c.setFillColor(rgb(0)); c.fillPath(); c.restoreGState()
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
