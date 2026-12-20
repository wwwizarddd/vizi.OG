import AppKit

// Render the same speaker grille and five amber light bars as the Mac icon.
// iOS applies the corner mask. Provide an opaque, full-bleed 1024 px source.
let bitmap = CGContext(data:nil, width:1024, height:1024, bitsPerComponent:8, bytesPerRow:4096,
                       space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
let context=NSGraphicsContext(cgContext:bitmap,flipped:false)
NSGraphicsContext.current = context
func gray(_ v: CGFloat) -> NSColor { .init(white:v, alpha:1) }
func color(_ r:CGFloat, _ g:CGFloat, _ b:CGFloat) -> NSColor { .init(srgbRed:r, green:g, blue:b, alpha:1) }
NSGradient(colors:[gray(0.25), gray(0.11), gray(0.035)])!.draw(in: NSRect(x:0,y:0,width:1024,height:1024),angle:-90)
for j in 0...60 {
    for i in 0...60 {
        let dot=NSRect(x:18*i+9*(j%2)-4, y:18*j-4, width:9,height:9)
        NSColor.white.withAlphaComponent(0.085).setFill()
        NSBezierPath(ovalIn:dot.offsetBy(dx:0,dy:-2)).fill()
        NSColor.black.withAlphaComponent(0.40).setFill()
        NSBezierPath(ovalIn:dot).fill()
    }
}
for (index,height) in [222,442,660,382,178].enumerated() {
    let rect=NSRect(x:168+149*index,y:512-height/2,width:92,height:height)
    let bar=NSBezierPath(roundedRect:rect,xRadius:46,yRadius:46)
    context.cgContext.saveGState()
    context.cgContext.setShadow(offset:.zero,blur:55,color:color(1,0.3,0).withAlphaComponent(0.54).cgColor)
    NSColor.orange.setFill()
    bar.fill()
    context.cgContext.restoreGState()
    NSGradient(colors:[color(1,0.92,0.70), color(1,0.57,0.14), color(0.84,0.22,0.03)])!.draw(in:bar,angle:-90)
    let inset = NSBezierPath(roundedRect:rect.insetBy(dx:3,dy:5),xRadius:43,yRadius:43)
    NSGradient(colors:[color(1,0.78,0.39),color(1,0.54,0.18),color(1,0.32,0.07)])!.draw(in:inset,angle:-90)
}
NSGraphicsContext.restoreGraphicsState()
let rep = NSBitmapImageRep(cgImage:bitmap.makeImage()!)
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"App/Assets.xcassets/AppIcon.appiconset/Wave.png"))
