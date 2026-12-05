import AppKit
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(red: 0.13, green: 0.15, blue: 0.21, alpha: 1),
           ending: NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))!.draw(in: path, angle: -90)
// TV ekran cercevesi
let screen = NSBezierPath(roundedRect: NSRect(x: 210, y: 300, width: 604, height: 420), xRadius: 50, yRadius: 50)
NSGradient(starting: NSColor(red: 0.31, green: 0.59, blue: 1.0, alpha: 1),
           ending: NSColor(red: 0.15, green: 0.36, blue: 0.85, alpha: 1))!.draw(in: screen, angle: -90)
// play ucgeni
let tri = NSBezierPath()
tri.move(to: NSPoint(x: 455, y: 410)); tri.line(to: NSPoint(x: 455, y: 610)); tri.line(to: NSPoint(x: 625, y: 510)); tri.close()
NSColor.white.setFill(); tri.fill()
// ayak
NSColor(red: 0.31, green: 0.59, blue: 1.0, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 412, y: 238, width: 200, height: 26), xRadius: 13, yRadius: 13).fill()
// yazi
let style = NSMutableParagraphStyle(); style.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 92, weight: .heavy),
  .foregroundColor: NSColor(red: 0.93, green: 0.93, blue: 0.96, alpha: 1), .paragraphStyle: style, .kern: 10]
("SRTN TV" as NSString).draw(in: NSRect(x: 100, y: 735, width: 824, height: 120), withAttributes: attrs)
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
