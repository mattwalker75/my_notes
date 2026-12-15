import AppKit
// usage: annotate <in.png> <out.png> "n:x,y" ...   (x, y in points from the top-left; the picture is 2 pixels a point)
let a = CommandLine.arguments
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!
let band = Int((Double(ProcessInfo.processInfo.environment["BAND"] ?? "0") ?? 0) * 2)   // white space added below, in points
let W = rep.pixelsWide, H = rep.pixelsHigh + band
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: out)!
NSGraphicsContext.current = ctx
let g = ctx.cgContext
g.setFillColor(NSColor.white.cgColor); g.fill(CGRect(x: 0, y: 0, width: W, height: H))
g.draw(rep.cgImage!, in: CGRect(x: 0, y: band, width: W, height: H - band))
let r: CGFloat = 26   // pixels: a 26-point badge
for spec in a.dropFirst(3) {
    let parts = spec.split(separator: ":"), xy = parts[1].split(separator: ",").map { CGFloat(Double($0)!) }
    let c = CGPoint(x: xy[0] * 2, y: CGFloat(H) - xy[1] * 2)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    g.setFillColor(NSColor.white.cgColor)
    g.fillEllipse(in: CGRect(x: c.x - r - 3, y: c.y - r - 3, width: (r + 3) * 2, height: (r + 3) * 2))
    g.restoreGState()
    g.setFillColor(NSColor(srgbRed: 0.86, green: 0.18, blue: 0.16, alpha: 1).cgColor)
    g.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    let s = NSAttributedString(string: String(parts[0]), attributes: [.font: NSFont.systemFont(ofSize: parts[0].count > 1 ? 27 : 30, weight: .bold), .foregroundColor: NSColor.white])
    let size = s.size()
    s.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
}
NSGraphicsContext.current = nil
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
