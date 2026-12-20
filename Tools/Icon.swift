import AppKit

let dest = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func gray(_ n: CGFloat) -> NSColor { .init(white: n, alpha: 1) }
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
}
func round(_ r: NSRect, _ c: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: c, yRadius: c) }
func gradient(_ path: NSBezierPath, _ colors: [NSColor]) {
    NSGradient(colors: colors)!.draw(in: path, angle: -90)
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let n = size * scale
        let factor = CGFloat(n) / 1024
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: factor, y: factor)
        let bounds = NSRect(x: 97, y: 97, width: 830, height: 830)
        let shell = round(bounds, 188)
        ctx.cgContext.saveGState()
        ctx.cgContext.setShadow(offset: .init(width: 0, height: -13*factor), blur: 20*factor, color: NSColor.black.withAlphaComponent(0.42).cgColor)
        gray(0.08).setFill()
        shell.fill()
        ctx.cgContext.restoreGState()
        gradient(shell,[gray(0.47), gray(0.14), gray(0.26), gray(0.075)])
        let face = round(bounds.insetBy(dx: 10, dy: 10), 179)
        gradient(face,[gray(0.245),gray(0.12),gray(0.045)])
        face.addClip()
        if n >= 128 {
            for i in 0..<60 {
                for j in 0..<60 {
                    let point = NSRect(x: 97+CGFloat(15*i+(j%2)*7),y: 91+CGFloat(15*j),width: 7,height: 7)
                    NSColor.white.withAlphaComponent(0.085).setFill()
                    NSBezierPath(ovalIn: point.offsetBy(dx: 0, dy: -1.7)).fill()
                    NSColor.black.withAlphaComponent(0.38).setFill()
                    NSBezierPath(ovalIn: point).fill()
                }
            }
        }
        for (i,h) in [182,362,538,313,146].enumerated() {
            let b = NSRect(x: 230 + 122*i, y: 512-h/2, width: 76, height: h)
            let bar = round(b, 38)
            ctx.cgContext.saveGState()
            ctx.cgContext.setShadow(offset: .zero, blur: 45*factor, color: rgb(1,0.31,0).withAlphaComponent(0.52).cgColor)
            NSColor.orange.setFill()
            bar.fill()
            ctx.cgContext.restoreGState()
            gradient(bar,[rgb(1,0.91,0.69),rgb(1,0.57,0.15),rgb(0.83,0.22,0.03)])
            gradient(round(b.insetBy(dx: 3, dy: 5),35),[rgb(1,0.78,0.39),rgb(1,0.53,0.19),rgb(1,0.32,0.07)])
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: dest.appendingPathComponent(name))
    }
}
