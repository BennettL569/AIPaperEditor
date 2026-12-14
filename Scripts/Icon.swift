import AppKit

let out = URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let w = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:w,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(w)/1024,y:CGFloat(w)/1024)
        let rect = NSRect(x:78,y:78,width:868,height:868)
        NSGradient(starting:NSColor(srgbRed:0.03,green:0.55,blue:0.46,alpha:1),
                   ending:NSColor(srgbRed:0.01,green:0.22,blue:0.22,alpha:1))!.draw(in:NSBezierPath(roundedRect:rect,xRadius:196,yRadius:196),angle:-65)
        NSColor.white.withAlphaComponent(0.98).setFill()
        let paper = NSBezierPath(roundedRect:NSRect(x:262,y:206,width:478,height:608),xRadius:48,yRadius:48)
        paper.fill()
        NSColor(srgbRed:0.035,green:0.41,blue:0.37,alpha:1).setFill()
        for (i,len) in [303,233,180].enumerated() {
            NSBezierPath(roundedRect:NSRect(x:343,y:665-i*102,width:len,height:40),xRadius:19,yRadius:19).fill()
        }
        let star = NSBezierPath()
        star.move(to:NSPoint(x:700,y:555))
        star.curve(to:NSPoint(x:889,y:353),controlPoint1:NSPoint(x:734,y:397),controlPoint2:NSPoint(x:745,y:390))
        star.curve(to:NSPoint(x:700,y:151),controlPoint1:NSPoint(x:745,y:317),controlPoint2:NSPoint(x:734,y:307))
        star.curve(to:NSPoint(x:511,y:353),controlPoint1:NSPoint(x:666,y:307),controlPoint2:NSPoint(x:655,y:317))
        star.curve(to:NSPoint(x:700,y:555),controlPoint1:NSPoint(x:655,y:390),controlPoint2:NSPoint(x:666,y:397))
        star.close()
        NSColor(srgbRed:0.01,green:0.30,blue:0.28,alpha:1).setStroke()
        star.lineJoinStyle = .round;star.lineWidth = 37;star.stroke()
        NSColor(srgbRed:0.61,green:0.98,blue:0.80,alpha:1).setFill();star.fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using:.png,properties:[:])!
        try png.write(to:out.appendingPathComponent("icon_\(size)x\(size)"+(scale == 2 ? "@2x":"")+".png"))
    }
}

