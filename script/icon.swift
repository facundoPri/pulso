import AppKit

let dir = URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for retina in [false,true] {
        let px = size * (retina ? 2 : 1)
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
        let t = AffineTransform(scale:CGFloat(px)/1024)
        (t as NSAffineTransform).concat()
        let bg=NSBezierPath(roundedRect:NSMakeRect(80,80,864,864),xRadius:194,yRadius:194)
        let shade=NSShadow()
        shade.shadowBlurRadius=27;shade.shadowOffset=NSMakeSize(0,-14)
        shade.shadowColor=NSColor.black.withAlphaComponent(0.36)
        NSGraphicsContext.saveGraphicsState()
        shade.set()
        NSColor.black.setFill(); bg.fill()
        NSGraphicsContext.restoreGraphicsState()
        func rgb(_ i: Int) -> NSColor { NSColor(srgbRed:CGFloat((i>>16)&255)/255,green:CGFloat((i>>8)&255)/255,blue:CGFloat(i&255)/255,alpha:1) }
        NSGradient(colors:[rgb(0x214a67),rgb(0x101e39),rgb(0x10142c)])!.draw(in:bg,angle:-75)
        NSColor.white.withAlphaComponent(0.2).setStroke()
        bg.lineWidth=6;bg.stroke()
        let glass=NSBezierPath(roundedRect:NSMakeRect(199,324,626,436),xRadius:69,yRadius:69)
        rgb(0x0A192C).setFill();glass.fill()
        rgb(0xC7ECFF).setStroke();glass.lineWidth=37;glass.stroke()
        let stand=NSBezierPath();stand.move(to:.init(x:393,y:229));stand.line(to:.init(x:631,y:229));stand.lineWidth=40;stand.lineCapStyle = .round;stand.stroke()
        let pulse=NSBezierPath()
        pulse.move(to:.init(x:282,y:520))
        for (x,y) in [(389,520),(463,653),(551,433),(616,563),(659,520),(742,520)] {pulse.line(to:.init(x:x,y:y))}
        pulse.lineWidth=44;pulse.lineJoinStyle = .round;pulse.lineCapStyle = .round
        let mint=rgb(0x4efad0)
        shade.shadowColor=mint.withAlphaComponent(0.36);shade.shadowBlurRadius=32;shade.shadowOffset = .zero;shade.set()
        mint.setStroke();pulse.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(size)x\(size)"+(retina ? "@2x" : "")+".png"
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
    }
}
