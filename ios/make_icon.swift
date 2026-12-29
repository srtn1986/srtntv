// iPhone simgesini cizer:  swift ios/make_icon.swift ios/SRTNTV/Assets.xcassets/AppIcon.appiconset/icon.png
import AppKit
let S = 1024
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
ctx.setFillColor(rgb(0x0a0b10)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
for (h, a, x, y, r) in [(0xc6ff00, 0.34, 120.0, 940.0, 760.0), (0x00e5ff, 0.34, 940.0, 60.0, 820.0), (0xff2d55, 0.20, 900.0, 980.0, 520.0)] {
    let g = CGGradient(colorsSpace: nil, colors: [rgb(h, a), rgb(h, 0)] as CFArray, locations: [0, 1])!
    let c = CGPoint(x: x, y: y)
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
}
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
func draw(_ s: String, _ pt: CGFloat, _ y: CGFloat) -> NSRect {
    let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: pt, weight: .heavy), .foregroundColor: NSColor.white, .kern: -pt * 0.03])
    let r = NSRect(origin: NSPoint(x: (CGFloat(S) - t.size().width) / 2, y: y), size: t.size())
    t.draw(at: r.origin); return r
}
_ = draw("SRTN", 290, 470)
let tv = draw("TV", 290, 200)
ctx.setShadow(offset: .zero, blur: 60, color: rgb(0xc6ff00, 0.9))
ctx.setFillColor(rgb(0xc6ff00))
ctx.addPath(CGPath(roundedRect: CGRect(x: tv.maxX + 14, y: tv.minY + 214, width: 66, height: 66), cornerWidth: 16, cornerHeight: 16, transform: nil)); ctx.fillPath()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
