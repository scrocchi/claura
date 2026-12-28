import AppKit

@main
enum Icon {
    @MainActor static func main() throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let n = size * scale
                let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let context = NSGraphicsContext(bitmapImageRep: bmp)!
                NSGraphicsContext.current = context
                context.cgContext.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
                let base = NSBezierPath(roundedRect: NSRect(x: 48, y: 48, width: 928, height: 928), xRadius: 215, yRadius: 215)
                NSGradient(starting: NSColor(srgbRed:0.18,green:0.25,blue:0.28,alpha:1),
                           ending: NSColor(srgbRed:0.05,green:0.06,blue:0.09,alpha:1))!.draw(in: base,angle: -75)
                context.cgContext.translateBy(x:512,y:512)
                for _ in 0..<4 {
                    let petal = NSBezierPath(ovalIn: NSRect(x:-158,y:-354,width:316,height:708))
                    NSColor(srgbRed:1,green:0.80,blue:0.56,alpha:0.95).setStroke()
                    petal.lineWidth=n<64 ? 42 : 24
                    petal.stroke()
                    context.cgContext.rotate(by:.pi/4)
                }
                NSGraphicsContext.current=nil
                let suffix = scale == 1 ? "" : "@2x"
                let filename = "icon_\(size)x\(size)\(suffix).png"
                try bmp.representation(using:.png,properties:[:])!.write(to: path.appendingPathComponent(filename))
            }
        }
    }
}
