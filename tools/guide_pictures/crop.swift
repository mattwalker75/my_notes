import AppKit
// usage: crop <in.png> <out.png> <x> <y> <w> <h>   (points from the top-left; the picture is 2 pixels a point)
let a = CommandLine.arguments
let img = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!
let v = a[3...6].map { Int(Double($0)! * 2) }
let x = max(0, v[0]), y = max(0, v[1])
let w = min(v[2], img.pixelsWide - x), h = min(v[3], img.pixelsHigh - y)
let cut = img.cgImage!.cropping(to: CGRect(x: x, y: y, width: w, height: h))!
try! NSBitmapImageRep(cgImage: cut).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print("\(a[2]): \(w) x \(h) pixels")
