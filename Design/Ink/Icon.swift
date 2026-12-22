import AppKit
let iconset = URL(fileURLWithPath:CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let side = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let g=context.cgContext
        g.scaleBy(x:CGFloat(side)/1024,y:CGFloat(side)/1024)
        let shape=NSBezierPath(roundedRect:NSMakeRect(92,92,840,840),xRadius:202,yRadius:202)
        g.saveGState()
        g.setShadow(offset:CGSize(width:0,height:-12),blur:29,color:NSColor.black.withAlphaComponent(0.24).cgColor)
        NSColor.white.setFill(); shape.fill()
        g.restoreGState()
        shape.addClip()
        func color(_ rgb: Int) -> NSColor {
            NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
        }
        NSGradient(colors:[color(0x152e60),color(0x3768ad),color(0x75a1e0)])!.draw(in:shape,angle:80)
        func stroke(_ points:[CGPoint],_ alpha:CGFloat, _ width:CGFloat) {
            g.beginPath();g.addLines(between:points);g.setLineWidth(width);g.setLineCap(.round);g.setLineJoin(.round)
            g.setStrokeColor(NSColor.white.withAlphaComponent(alpha).cgColor);g.strokePath()
        }
        stroke([.init(x:275,y:352),.init(x:275,y:654),.init(x:503,y:426),.init(x:723,y:654),.init(x:723,y:352)],1,83)
        stroke([.init(x:394,y:288),.init(x:612,y:288)],0.7,32)
        color(0xffcea1).setFill()
        NSBezierPath(ovalIn:NSMakeRect(448,603,110,110)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let path="icon_\(base)x\(base)" + (scale==2 ? "@2x":"") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent(path))
    }
}
