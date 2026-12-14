import AppKit

let types = ["icp4", "ic11", "icp5", "ic12", "ic07", "ic13", "ic08", "ic14", "ic09", "ic10"]
func chunk(_ name: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(name.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var entries = Data()
var index = 0
for point in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = point * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n) / 128)
        transform.concat()
        let base = NSBezierPath(roundedRect: NSRect(x: 8,y: 8,width: 112,height: 112), xRadius: 26,yRadius: 26)
        NSGradient(starting: NSColor(red: 0.08, green: 0.1, blue: 0.17, alpha: 1), ending: NSColor(red: 0.16, green: 0.22, blue: 0.28, alpha: 1))!.draw(in: base, angle: 80)
        let accent = NSColor(red: 0.35, green: 0.91, blue: 0.76, alpha: 1)
        accent.setStroke()
        let chip = NSBezierPath(roundedRect: NSRect(x: 32,y: 32,width: 64,height: 64), xRadius: 12,yRadius: 12)
        chip.lineWidth = 5
        chip.stroke()
        for i in 0..<3 {
            let left = CGFloat(43 + 16 * i)
            (i == 1 ? NSColor(red: 0.65, green: 0.66, blue: 1, alpha: 1) : accent).setFill()
            NSBezierPath(roundedRect: NSRect(x: left,y: 45,width: 10,height: [18,36,27][i]),xRadius: 4,yRadius: 4).fill()
            accent.setFill()
            for start in [21.0, 95.0] {
                for rect in [NSRect(x: left+2,y: start,width: 6,height: 12), NSRect(x: start,y: left+2,width: 12,height: 6)] {
                    NSBezierPath(roundedRect: rect,xRadius: 3,yRadius: 3).fill()
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        entries += chunk(types[index], bitmap.representation(using: .png, properties: [:])!)
        index += 1
    }
}
try chunk("icns", entries).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
