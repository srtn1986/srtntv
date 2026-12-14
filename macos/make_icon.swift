import AppKit
let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let r = NSRect(x: 100, y: 100, width: 824, height: 824)
NSColor(calibratedRed: 0x12/255, green: 0x14/255, blue: 0x1b/255, alpha: 1).setFill()
NSBezierPath(roundedRect: r, xRadius: 185, yRadius: 185).fill()
NSColor(calibratedRed: 0x3b/255, green: 0x82/255, blue: 0xf6/255, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 230, y: 300, width: 564, height: 22), xRadius: 11, yRadius: 11).fill()
func draw(_ s: String, _ pt: CGFloat, _ y: CGFloat) {
  let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: pt, weight: .heavy), .foregroundColor: NSColor(calibratedWhite: 0.93, alpha: 1)]
  let t = NSAttributedString(string: s, attributes: a); let w = t.size().width
  t.draw(at: NSPoint(x: (size - w)/2, y: y))
}
draw("SRTN", 230, 470); draw("TV", 170, 340 - 20)
NSColor(calibratedRed: 0x3b/255, green: 0x82/255, blue: 0xf6/255, alpha: 1).setFill()
NSBezierPath(rect: NSRect(x: 640, y: 440, width: 38, height: 38)).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon_1024.png"))
