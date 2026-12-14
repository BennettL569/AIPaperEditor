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
        let tile = NSBezierPath(roundedRect:rect,xRadius:196,yRadius:196)
        let blue = NSColor(srgbRed:0.09,green:0.36,blue:0.85,alpha:1)
        let violet = NSColor(srgbRed:0.30,green:0.19,blue:0.77,alpha:1)
        NSGradient(colors:[NSColor(srgbRed:0.27,green:0.81,blue:1,alpha:1),blue,violet])!
            .draw(in:tile,angle:-62)
        ctx.saveGState()
        tile.addClip()
        let gloss = NSBezierPath(ovalIn:NSRect(x:-170,y:526,width:1180,height:630))
        NSGradient(starting:NSColor.white.withAlphaComponent(0.13),ending:NSColor.white.withAlphaComponent(0))!
            .draw(in:gloss,angle:90)
        NSColor.white.withAlphaComponent(0.25).setStroke()
        tile.lineWidth = 12
        tile.stroke()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-20),blur:38,color:violet.withAlphaComponent(0.4).cgColor)
        ctx.translateBy(x:512,y:512)
        ctx.rotate(by:0.14)
        ctx.translateBy(x:-512,y:-512)
        NSColor.white.withAlphaComponent(0.46).setFill()
        NSBezierPath(roundedRect:NSRect(x:211,y:201,width:479,height:608),xRadius:48,yRadius:48).fill()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:1,height:-4),blur:28,color:blue.withAlphaComponent(0.42).cgColor)
        NSColor.white.withAlphaComponent(0.98).setFill()
        let paper = NSBezierPath(roundedRect:NSRect(x:262,y:206,width:478,height:608),xRadius:48,yRadius:48)
        paper.fill()
        NSColor(srgbRed:0.12,green:0.36,blue:0.81,alpha:1).setFill()
        for (i,len) in [303,233,180].enumerated() {
            NSBezierPath(roundedRect:NSRect(x:343,y:665-i*102,width:len,height:40),xRadius:19,yRadius:19).fill()
        }
        ctx.restoreGState()
        let star = NSBezierPath()
        star.move(to:NSPoint(x:700,y:555))
        star.curve(to:NSPoint(x:889,y:353),controlPoint1:NSPoint(x:734,y:397),controlPoint2:NSPoint(x:745,y:390))
        star.curve(to:NSPoint(x:700,y:151),controlPoint1:NSPoint(x:745,y:317),controlPoint2:NSPoint(x:734,y:307))
        star.curve(to:NSPoint(x:511,y:353),controlPoint1:NSPoint(x:666,y:307),controlPoint2:NSPoint(x:655,y:317))
        star.curve(to:NSPoint(x:700,y:555),controlPoint1:NSPoint(x:655,y:390),controlPoint2:NSPoint(x:666,y:397))
        star.close()
        blue.setStroke()
        star.lineJoinStyle = .round;star.lineWidth = 37;star.stroke()
        NSGradient(starting:.white,ending:NSColor(srgbRed:0.51,green:0.93,blue:1,alpha:1))!.draw(in:star,angle:-60)
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using:.png,properties:[:])!
        try png.write(to:out.appendingPathComponent("icon_\(size)x\(size)"+(scale == 2 ? "@2x":"")+".png"))
    }
}

