import AppKit
// usage: paste <base.png> <over.png> <out.png> <x> <y>
//   x, y: where the top-left corner of <over> goes, in points from the top-left of <base> (2 pixels a point)
//
// Puts one picture on another with rounded corners, a soft shadow and a thin edge. For a popover, which the app
// draws into a picture of its own: this puts it back where it opens.
//
// LIGHT=1: a popover's ground is see-through on screen and comes out as flat grey in these pictures. Its
// lightness is scaled so that the ground is nearly white, as it looks on screen in the light look.
let a = CommandLine.arguments
func load(_ path: String) -> NSBitmapImageRep { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: path)))! }
func canvas(_ w: Int, _ h: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}
let base = load(a[1]), raw = load(a[2])
let x = CGFloat(Double(a[4])! * 2), y = CGFloat(Double(a[5])! * 2)
let ow = raw.pixelsWide, oh = raw.pixelsHigh

// the picture to put on, in a form whose pixels can be changed
let over = canvas(ow, oh)
NSGraphicsContext(bitmapImageRep: over)!.cgContext.draw(raw.cgImage!, in: CGRect(x: 0, y: 0, width: ow, height: oh))
if ProcessInfo.processInfo.environment["LIGHT"] == "1", let p = over.bitmapData {
    let row = over.bytesPerRow
    // the ground is the colour of its top-left corner; each of red, green and blue is scaled so that becomes 246
    let k = (0..<3).map { 246.0 / max(1, Double(p[$0])) }
    for j in 0..<oh { for i in 0..<ow {
        let at = j * row + i * 4
        for c in 0..<3 { p[at + c] = UInt8(min(255, (Double(p[at + c]) * k[c]).rounded())) }
    } }
}

let W = base.pixelsWide, H = base.pixelsHigh
let out = canvas(W, H)
let g = NSGraphicsContext(bitmapImageRep: out)!.cgContext
g.draw(base.cgImage!, in: CGRect(x: 0, y: 0, width: W, height: H))
let place = CGRect(x: x, y: CGFloat(H) - y - CGFloat(oh), width: CGFloat(ow), height: CGFloat(oh))
let shape = CGPath(roundedRect: place, cornerWidth: 20, cornerHeight: 20, transform: nil)
g.saveGState()
g.setShadow(offset: CGSize(width: 0, height: -8), blur: 32, color: NSColor.black.withAlphaComponent(0.30).cgColor)
g.addPath(shape); g.setFillColor(NSColor.white.cgColor); g.fillPath()
g.restoreGState()
g.saveGState(); g.addPath(shape); g.clip(); g.draw(over.cgImage!, in: place); g.restoreGState()
g.addPath(shape); g.setStrokeColor(NSColor.black.withAlphaComponent(0.18).cgColor); g.setLineWidth(1); g.strokePath()
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[3]))
print("\(a[3]): \(W) x \(H) pixels")
