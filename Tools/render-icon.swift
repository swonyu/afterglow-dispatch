import AppKit
import ImageIO
import UniformTypeIdentifiers

// Original Echo Courier artwork. No external image, font or texture assets.
// Run: swift -module-cache-path /tmp/echo-icon-cache Tools/render-icon.swift
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let output = root.appendingPathComponent("Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let size: CGFloat = 1024
let bitmap = CGContext(data:nil, width:Int(size), height:Int(size), bitsPerComponent:8, bytesPerRow:0, space:CGColorSpace(name:CGColorSpace.sRGB)!, bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let context = NSGraphicsContext(cgContext:bitmap,flipped:false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
let ink = NSColor(srgbRed: 16/255, green: 38/255, blue: 53/255, alpha: 1)
let apricot = NSColor(srgbRed: 1, green: 186/255, blue: 122/255, alpha: 1)
let mint = NSColor(srgbRed: 133/255, green: 224/255, blue: 206/255, alpha: 1)
let lilac = NSColor(srgbRed: 183/255, green: 179/255, blue: 237/255, alpha: 1)
let cream = NSColor(srgbRed: 255/255, green: 237/255, blue: 208/255, alpha: 1)
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: NSColor) {
    color.setFill(); NSBezierPath(roundedRect: NSRect(x:x,y:y,width:w,height:h), xRadius:r,yRadius:r).fill()
}
func line(_ pts:[NSPoint], _ color:NSColor, _ width:CGFloat) {
    guard let first = pts.first else { return }
    let path=NSBezierPath(); path.move(to:first); for p in pts.dropFirst(){path.line(to:p)}
    path.lineWidth=width; path.lineCapStyle = .round; path.lineJoinStyle = .round; color.setStroke(); path.stroke()
}
func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:NSColor) { color.setFill(); NSBezierPath(ovalIn:NSRect(x:x,y:y,width:w,height:h)).fill() }
let bg = NSGradient(colorsAndLocations:(NSColor(srgbRed:0.12,green:0.27,blue:0.33,alpha:1),0),(ink,1))!
bg.draw(in:NSRect(x:0,y:0,width:size,height:size),angle:-70)
// Quiet postal grid and soft inset sun.
for x in stride(from:CGFloat(0),through:size,by:64) { line([NSPoint(x:x,y:0),NSPoint(x:x,y:size)],cream.withAlphaComponent(0.025),1) }
for y in stride(from:CGFloat(0),through:size,by:64) { line([NSPoint(x:0,y:y),NSPoint(x:size,y:y)],cream.withAlphaComponent(0.025),1) }
oval(500,510,440,440,lilac.withAlphaComponent(0.07))
oval(540,550,360,360,lilac.withAlphaComponent(0.04))
// An orbit joins the echo and courier. Dashed trailing segments imply a replay.
let orbit=NSBezierPath(); orbit.appendArc(withCenter:NSPoint(x:512,y:505),radius:365,startAngle:165,endAngle:445,clockwise:false)
orbit.lineWidth=7; orbit.lineCapStyle = .round; mint.withAlphaComponent(0.24).setStroke(); orbit.stroke()
for i in 0..<5 { rect(108 + CGFloat(i)*31, 545 + CGFloat(i)*12, 16, 7, 3.5, mint.withAlphaComponent(0.2+CGFloat(i)*0.07)) }
// Echo, a warm friendly second silhouette, occupies the rear left.
func courier(x:CGFloat,y:CGFloat,scale:CGFloat,echo:Bool) {
    NSGraphicsContext.saveGraphicsState()
    let transform=NSAffineTransform(); transform.translateX(by:x,yBy:y); transform.concat()
    let scaling=NSAffineTransform(); scaling.scale(by:scale); scaling.concat()
    let body=echo ? mint.withAlphaComponent(0.22) : apricot
    let bright=echo ? mint.withAlphaComponent(0.38) : cream
    let dark=echo ? mint.withAlphaComponent(0.64) : ink
    // Sole shadow and boots.
    oval(-116,-19,300,37,ink.withAlphaComponent(echo ? 0.1 : 0.45))
    rect(-89,0,80,79,25,dark); rect(82,0,80,79,25,dark)
    rect(-89,3,80,18,9,echo ? mint.withAlphaComponent(0.35) : lilac)
    rect(82,3,80,18,9,echo ? mint.withAlphaComponent(0.35) : lilac)
    // Satchel backpack is silhouetted before body.
    rect(-152,143,100,206,32,echo ? mint.withAlphaComponent(0.18) : lilac)
    rect(-154,201,101,18,8,echo ? mint.withAlphaComponent(0.27) : cream.withAlphaComponent(0.55))
    // Rounded torso.
    rect(-106,61,244,288,62,body)
    rect(-86,83,204,94,30,echo ? mint.withAlphaComponent(0.10) : NSColor(srgbRed:0.90,green:0.50,blue:0.30,alpha:1))
    // Soft helmet.
    rect(-140,290,311,244,86,body)
    rect(-124,312,280,201,72,bright)
    // Face visor.
    rect(-99,338,234,131,52,dark)
    if echo {
        line([NSPoint(x:-57,y:401),NSPoint(x:-35,y:410),NSPoint(x:-14,y:402)],mint,9)
        line([NSPoint(x:47,y:401),NSPoint(x:68,y:410),NSPoint(x:89,y:402)],mint,9)
    } else {
        rect(-55,382,20,43,10,mint); rect(55,382,20,43,10,mint)
        line([NSPoint(x:1,y:367),NSPoint(x:19,y:362),NSPoint(x:37,y:367)],cream.withAlphaComponent(0.8),5)
    }
    // Antenna and postal insignia.
    line([NSPoint(x:17,y:534),NSPoint(x:17,y:572)],bright,15)
    oval(0,558,34,34,echo ? mint : lilac)
    rect(-44,225,122,67,19,echo ? mint.withAlphaComponent(0.18) : ink.withAlphaComponent(0.15))
    line([NSPoint(x:-18,y:259),NSPoint(x:17,y:238),NSPoint(x:52,y:259)],bright,8)
    if !echo {
       // Parcel, nestled in right arm. The tape and diagonal seam read at small size.
       rect(105,105,137,152,23,ink.withAlphaComponent(0.55))
       rect(100,113,133,152,23,cream)
       rect(151,114,31,149,0,apricot)
       line([NSPoint(x:111,y:230),NSPoint(x:165,y:204),NSPoint(x:222,y:230)],ink.withAlphaComponent(0.3),5)
       rect(64,110,59,107,28,apricot)
       line([NSPoint(x:81,y:133),NSPoint(x:106,y:130)],cream.withAlphaComponent(0.4),5)
    }
    NSGraphicsContext.restoreGraphicsState()
}
courier(x:330,y:267,scale:0.87,echo:true)
// Echo landing pad and dashes.
rect(164,237,235,12,6,mint.withAlphaComponent(0.55))
rect(207,210,150,5,2.5,mint.withAlphaComponent(0.22))
courier(x:578,y:184,scale:1.04,echo:false)
// Tiny four-point delivery star.
let star = NSBezierPath(); star.move(to:NSPoint(x:833,y:746)); star.line(to:NSPoint(x:846,y:712)); star.line(to:NSPoint(x:880,y:699)); star.line(to:NSPoint(x:846,y:686)); star.line(to:NSPoint(x:833,y:652)); star.line(to:NSPoint(x:820,y:686)); star.line(to:NSPoint(x:786,y:699)); star.line(to:NSPoint(x:820,y:712)); star.close(); apricot.setFill(); star.fill()
oval(149,737,13,13,mint.withAlphaComponent(0.75)); oval(880,361,10,10,lilac.withAlphaComponent(0.75))
NSGraphicsContext.restoreGraphicsState()
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination,bitmap.makeImage()!,nil)
precondition(CGImageDestinationFinalize(destination))
print(output.path)
