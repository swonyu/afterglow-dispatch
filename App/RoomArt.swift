import SwiftUI

struct RoomCanvas: View {
    let engine: GameEngine
    var reducedMotion: Bool
    var amberSatchel: Bool = false

    var body: some View {
        Canvas { context, size in
            // Keep the artwork in the engine's 360 × 400 coordinate space.
            context.scaleBy(x: size.width / 360, y: size.height / 400)
            RoomPainter.draw(context: &context, engine: engine, reducedMotion: reducedMotion, amberSatchel: amberSatchel)
        }
    }
}

enum RoomPainter {
    static func rect(_ r: ERect) -> CGRect { CGRect(x: r.x, y: 400 - r.y - r.height, width: r.width, height: r.height) }
    static func round(_ rect: CGRect, _ radius: CGFloat) -> Path { Path(roundedRect: rect, cornerRadius: radius) }

    // Original vector artwork: fixed geometry, no textures, filters, or independent animation.
    static func nightSky(context: inout GraphicsContext, height: Double, moonCenter: CGPoint, moonDiameter: Double = 30, crescent: Bool = true) {
        let frame = CGRect(x: 0, y: 0, width: 360, height: height)
        context.fill(Path(frame), with: .linearGradient(
            Gradient(colors: [Color(red: 0.08, green: 0.20, blue: 0.28), Color(red: 0.055, green: 0.145, blue: 0.195), Postal.ink]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
        context.fill(Path(CGRect(x: 0, y: height * 0.45, width: 360, height: height * 0.55)), with: .linearGradient(
            Gradient(colors: [Postal.mint.opacity(0), Postal.mint.opacity(0.035)]),
            startPoint: CGPoint(x: 0, y: height * 0.45), endPoint: CGPoint(x: 0, y: height)))

        // Batch the fixed stars into two paths instead of separate draw calls.
        var brightStars = Path()
        var quietStars = Path()
        for i in 0..<(height > 300 ? 42 : 18) {
            let x = Double((i * 67 + 19) % 350)
            let y = Double((i * 43 + 28) % 270) * height / 400
            let radius = i % 5 == 0 ? 1.4 : 0.7
            let star = Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2))
            if i % 3 == 0 { brightStars.addPath(star) }
            else { quietStars.addPath(star) }
        }
        context.fill(brightStars, with: .color(Postal.cream.opacity(0.48)))
        context.fill(quietStars, with: .color(Postal.secondary.opacity(0.3)))
        context.fill(Path(ellipseIn: CGRect(x: moonCenter.x - 74, y: moonCenter.y - 74, width: 148, height: 148)), with: .radialGradient(
            Gradient(colors: [Postal.peach.opacity(0.14), Postal.peach.opacity(0)]),
            center: moonCenter, startRadius: 12, endRadius: 74))
        let ringRadius = moonDiameter / 2 + 14
        context.stroke(Path(ellipseIn: CGRect(x: moonCenter.x - ringRadius, y: moonCenter.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)),
                       with: .color(Postal.peach.opacity(0.16)), lineWidth: 1)
        let moonRect = CGRect(x: moonCenter.x - moonDiameter / 2, y: moonCenter.y - moonDiameter / 2, width: moonDiameter, height: moonDiameter)
        var moon = Path(ellipseIn: moonRect)
        if crescent {
            // A solid crescent keeps the sky gradient visible through its open side.
            let x = moonRect.minX
            let y = moonRect.minY
            let scale = moonDiameter / 30
            func point(_ dx: Double, _ dy: Double) -> CGPoint { CGPoint(x: x + dx * scale, y: y + dy * scale) }
            moon = Path()
            moon.move(to: point(18, 0))
            moon.addCurve(to: point(2, 13), control1: point(9, -1), control2: point(2, 5))
            moon.addCurve(to: point(17, 30), control1: point(0, 23), control2: point(8, 30))
            moon.addCurve(to: point(30, 21), control1: point(23, 31), control2: point(28, 26))
            moon.addCurve(to: point(10, 12), control1: point(19, 25), control2: point(10, 21))
            moon.addCurve(to: point(18, 0), control1: point(10, 6), control2: point(13, 2))
            moon.closeSubpath()
        }
        context.fill(moon, with: .linearGradient(Gradient(colors: [Postal.peach, Postal.peach.opacity(0.78)]),
                                                startPoint: moonRect.origin, endPoint: CGPoint(x: moonRect.maxX, y: moonRect.maxY)))
    }

    static func skyline(context: inout GraphicsContext, height: Double, scale: Double = 1) {
        var distant = Path()
        var buildings = Path()
        var sideFaces = Path()
        var mintWindows = Path()
        var warmWindows = Path()
        for i in 0..<10 {
            let x = Double(i * 43 - 12)
            let h = Double(64 + (i * 31) % 75) * scale
            distant.addPath(round(CGRect(x: x, y: height - h - 25 * scale, width: 34, height: h + 25 * scale), 3))
        }
        context.fill(distant, with: .linearGradient(
            Gradient(colors: [Color(red: 0.11, green: 0.25, blue: 0.29).opacity(0.52), Postal.panel.opacity(0.25)]),
            startPoint: CGPoint(x: 0, y: height - 170 * scale), endPoint: CGPoint(x: 0, y: height)))
        for i in 0..<9 {
            let x = Double(i * 47 - 22)
            let h = Double(55 + (i * 23) % 94) * scale
            let r = CGRect(x: x, y: height - h, width: 39, height: h)
            buildings.addPath(round(r, 5))
            sideFaces.addPath(round(CGRect(x: r.maxX - 8, y: r.minY + 5, width: 8, height: h - 5), 2))
            for j in 0..<3 {
                let window = CGRect(x: x + 8, y: height - h + 10 + Double(j * 22) * scale, width: 4, height: 7 * scale)
                if window.maxY < height - 3 {
                    if i % 3 == 0 { warmWindows.addPath(round(window, 1)) }
                    else { mintWindows.addPath(round(window, 1)) }
                }
            }
        }
        context.fill(buildings, with: .linearGradient(
            Gradient(colors: [Color(red: 0.10, green: 0.23, blue: 0.27), Color(red: 0.065, green: 0.15, blue: 0.19)]),
            startPoint: CGPoint(x: 0, y: height - 150 * scale), endPoint: CGPoint(x: 0, y: height)))
        context.fill(sideFaces, with: .color(Postal.ink.opacity(0.28)))
        context.fill(mintWindows, with: .color(Postal.mint.opacity(0.18)))
        context.fill(warmWindows, with: .color(Postal.peach.opacity(0.24)))
    }

    static func platform(_ r: CGRect, context: inout GraphicsContext) {
        // The bright top remains exactly on the collision surface.
        let extrusion = CGRect(x: r.minX, y: r.minY + 4, width: r.width, height: max(r.height, 13))
        context.fill(round(extrusion, 4), with: .color(Color(red: 0.03, green: 0.10, blue: 0.14)))
        context.fill(round(r, 4), with: .linearGradient(
            Gradient(colors: [Color(red: 0.17, green: 0.34, blue: 0.38), Color(red: 0.11, green: 0.25, blue: 0.30)]),
            startPoint: r.origin, endPoint: CGPoint(x: r.minX, y: r.maxY)))
        context.stroke(round(r.insetBy(dx: 0.5, dy: 0.5), 3.5), with: .color(Postal.mint.opacity(0.16)), lineWidth: 1)
        context.fill(round(CGRect(x: r.minX, y: r.minY, width: r.width, height: 3), 1.5), with: .color(Postal.mint.opacity(0.78)))
        if r.width > 45 {
            var rivets = Path()
            for i in stride(from: 12.0, to: r.width - 6, by: 20) {
                rivets.addEllipse(in: CGRect(x: r.minX + i, y: r.minY + 8, width: 2, height: 2))
            }
            context.fill(rivets, with: .color(Postal.mint.opacity(0.23)))
        }
    }

    static func nightStamp(at center: CGPoint, context: inout GraphicsContext) {
        var diamond = Path()
        diamond.move(to: CGPoint(x: center.x, y: center.y - 9))
        diamond.addLine(to: CGPoint(x: center.x + 8, y: center.y))
        diamond.addLine(to: CGPoint(x: center.x, y: center.y + 9))
        diamond.addLine(to: CGPoint(x: center.x - 8, y: center.y))
        diamond.closeSubpath()
        context.stroke(Path(ellipseIn: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)), with: .color(Postal.peach.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        context.fill(diamond, with: .color(Postal.peach))
        context.fill(Path(ellipseIn: CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)), with: .color(Postal.ink))
    }

    static func draw(context: inout GraphicsContext, engine: GameEngine, reducedMotion: Bool, amberSatchel: Bool = false) {
        nightSky(context: &context, height: 400, moonCenter: CGPoint(x: 293, y: 57))
        skyline(context: &context, height: 400)

        // Relay wires retain solid/dashed and check/letter cues as well as their colors.
        let goalRect = rect(engine.room.goal)
        for (index, plate) in engine.room.plates.enumerated() {
            let r = rect(plate.rect)
            let active = engine.activePlateIDs.contains(plate.id)
            var cable = Path()
            cable.move(to: CGPoint(x: r.midX, y: r.midY))
            cable.addLine(to: CGPoint(x: r.midX, y: r.midY + 18 + Double(index * 6)))
            cable.addLine(to: CGPoint(x: goalRect.midX, y: r.midY + 18 + Double(index * 6)))
            cable.addLine(to: CGPoint(x: goalRect.midX, y: goalRect.maxY))
            context.stroke(cable, with: .color(active ? Postal.mint.opacity(0.55) : Postal.lilac.opacity(0.18)), style: StrokeStyle(lineWidth: 1.3, dash: active ? [] : [3, 5]))
        }

        for ledge in engine.room.platforms { platform(rect(ledge.rect), context: &context) }

        for (index, plate) in engine.room.plates.enumerated() {
            let r = rect(plate.rect)
            let active = engine.activePlateIDs.contains(plate.id)
            context.fill(round(r.insetBy(dx: -2, dy: -2), 4), with: .color(Postal.mint.opacity(active ? 0.22 : 0.05)))
            context.fill(round(r, 3), with: .color(active ? Postal.mint : Postal.lilac))
            let symbol = active ? "✓" : String(UnicodeScalar(65 + index)!)
            drawText(symbol, at: CGPoint(x: r.midX, y: r.minY - 12), size: 10, color: active ? Postal.mint : Postal.lilac, context: &context)
        }

        // The delivery terminal keeps its distinct open/closed silhouette.
        context.fill(round(goalRect.insetBy(dx: -4, dy: -3), 12), with: .color(Postal.ink))
        context.fill(round(goalRect, 8), with: .linearGradient(Gradient(colors: [Postal.panel, Postal.ink]),
                                                            startPoint: goalRect.origin, endPoint: CGPoint(x: goalRect.maxX, y: goalRect.maxY)))
        context.stroke(round(goalRect, 8), with: .color(engine.gateOpen ? Postal.peach : Postal.secondary.opacity(0.6)), lineWidth: 2)
        if engine.gateOpen {
            context.fill(round(goalRect.insetBy(dx: 4, dy: 4), 5), with: .color(Postal.peach.opacity(0.13)))
            let mail = CGRect(x: goalRect.midX - 9, y: goalRect.midY - 5, width: 18, height: 12)
            context.stroke(round(mail, 2), with: .color(Postal.peach), lineWidth: 1.5)
            var flap = Path(); flap.move(to: mail.origin); flap.addLine(to: CGPoint(x: mail.midX, y: mail.midY)); flap.addLine(to: CGPoint(x: mail.maxX, y: mail.minY))
            context.stroke(flap, with: .color(Postal.peach), lineWidth: 1)
        } else {
            for y in stride(from: goalRect.minY + 7, to: goalRect.maxY - 3, by: 9) {
                context.stroke(Path(CGRect(x: goalRect.minX + 5, y: y, width: goalRect.width - 10, height: 1)), with: .color(Postal.secondary.opacity(0.45)), lineWidth: 1)
            }
        }
        drawText("POST", at: CGPoint(x: goalRect.midX, y: goalRect.minY - 12), size: 8, color: engine.gateOpen ? Postal.peach : Postal.secondary, context: &context)

        if let stamp = engine.room.stamp, !engine.stampsCollected {
            nightStamp(at: CGPoint(x: stamp.x, y: 400 - stamp.y), context: &context)
        }

        if !engine.echoFrames.isEmpty {
            var route = Path()
            for (index, f) in engine.echoFrames.enumerated() where index % 12 == 0 {
                let point = CGPoint(x: f.x + 10, y: 400 - f.y - 13)
                if route.isEmpty { route.move(to: point) } else { route.addLine(to: point) }
            }
            context.stroke(route, with: .color(Postal.mint.opacity(0.22)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 6]))
        }
        if let echo = engine.echoFrame {
            var ghost = context
            ghost.opacity = 0.57
            courier(x: echo.x, y: echo.y, color: Postal.mint, facing: echo.facing, echo: true, context: &ghost)
            let top = CGPoint(x: echo.x - 4, y: 400 - echo.y - 26)
            context.stroke(Path(CGRect(x: top.x, y: top.y, width: 28, height: 1)), with: .color(Postal.mint), lineWidth: 2)
        }
        courier(x: engine.player.x, y: engine.player.y, color: Postal.peach, facing: engine.player.vx < -0.1 ? -1 : 1, echo: false, amberSatchel: amberSatchel, context: &context)

        if !reducedMotion && !engine.player.grounded && abs(engine.player.vx) > 1 {
            let x = engine.player.x + 9 - engine.player.vx * 0.06
            let y = 400 - engine.player.y - 9
            for i in 0..<3 {
                context.fill(Path(ellipseIn: CGRect(x: x - Double(i * 5), y: y + Double(i * 2), width: 2, height: 2)), with: .color(Postal.peach.opacity(0.4 - Double(i) * 0.1)))
            }
        }

        drawText("AFTERGLOW / NIGHT POST", at: CGPoint(x: 90, y: 21), size: 8, color: Postal.secondary.opacity(0.55), context: &context)
        drawText(String(format: "%02d", engine.room.id), at: CGPoint(x: 334, y: 378), size: 10, color: Postal.secondary.opacity(0.4), context: &context)
    }

    static func courier(x: Double, y: Double, color: Color, facing: Int, echo: Bool, amberSatchel: Bool = false, context: inout GraphicsContext) {
        let top = 400 - y - 26
        // Keep the friendly silhouette and eye positions legible at compact display sizes.
        context.fill(round(CGRect(x: x + 1, y: top + 3, width: 18, height: 18), 6), with: .color(color))
        var helmetLight = Path()
        helmetLight.move(to: CGPoint(x: x + 4, y: top + 7))
        helmetLight.addQuadCurve(to: CGPoint(x: x + 12, y: top + 5), control: CGPoint(x: x + 5, y: top + 4))
        context.stroke(helmetLight, with: .color(Postal.cream.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        context.fill(round(CGRect(x: x + 5, y: top + 8, width: 12, height: 7), 3), with: .color(Postal.ink))
        context.fill(Path(ellipseIn: CGRect(x: x + (facing < 0 ? 7 : 10), y: top + 10, width: 2, height: 2)), with: .color(Postal.cream))
        context.fill(Path(ellipseIn: CGRect(x: x + (facing < 0 ? 11 : 14), y: top + 10, width: 2, height: 2)), with: .color(Postal.cream))
        context.fill(round(CGRect(x: x + 4, y: top + 19, width: 5, height: 7), 2), with: .color(color))
        context.fill(round(CGRect(x: x + 12, y: top + 19, width: 5, height: 7), 2), with: .color(color))
        var boots = Path()
        boots.addPath(round(CGRect(x: x + 4, y: top + 24, width: 5, height: 2), 1))
        boots.addPath(round(CGRect(x: x + 12, y: top + 24, width: 5, height: 2), 1))
        context.fill(boots, with: .color(Postal.ink.opacity(0.22)))
        context.stroke(Path(CGRect(x: x + 8, y: top, width: 1, height: 4)), with: .color(color), lineWidth: 1)
        context.fill(Path(ellipseIn: CGRect(x: x + 6, y: top - 1, width: 5, height: 3)), with: .color(echo ? Postal.cream : Postal.mint))

        let bagX = facing < 0 ? x + 16 : x - 3
        let bag = CGRect(x: bagX, y: top + 13, width: 8, height: 9)
        let usesAmber = amberSatchel && !echo
        let trim = usesAmber ? Color(red: 1, green: 0.66, blue: 0.20) : (echo ? Postal.mint.opacity(0.55) : Postal.cream.opacity(0.38))
        // Amber changes only the trim. The bag remains lilac; echoes remain mint.
        context.fill(round(bag, 2), with: .color(echo ? Postal.mint : Postal.lilac))
        context.stroke(round(bag.insetBy(dx: 0.6, dy: 0.6), 1.5), with: .color(trim), lineWidth: usesAmber ? 1.5 : 1)
        context.stroke(Path(CGRect(x: bagX + 2, y: top + 16, width: 4, height: 1)), with: .color(Postal.ink.opacity(0.5)), lineWidth: 1)
        context.fill(round(CGRect(x: bagX + 3, y: top + 17, width: 2, height: 2), 0.5), with: .color(usesAmber ? trim : Postal.ink.opacity(0.35)))
    }

    static func drawText(_ string: String, at point: CGPoint, size: Double, color: Color, context: inout GraphicsContext) {
        context.draw(Text(string).font(.system(size: size, weight: .bold, design: .monospaced)).foregroundStyle(color), at: point)
    }
}

struct DepotIllustration: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 360, y: size.height / 245)
            RoomPainter.nightSky(context: &context, height: 245, moonCenter: CGPoint(x: 285, y: 45), moonDiameter: 46, crescent: false)
            RoomPainter.skyline(context: &context, height: 245, scale: 0.62)
            var orbit = Path(); orbit.addEllipse(in: CGRect(x: 44, y: 22, width: 260, height: 160))
            context.stroke(orbit, with: .color(Postal.mint.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 7]))
            for (x, y, width) in [(32.0, 160.0, 90.0), (138.0, 129.0, 76.0), (240.0, 102.0, 84.0)] {
                RoomPainter.platform(CGRect(x: x, y: y, width: width, height: 14), context: &context)
            }
            RoomPainter.nightStamp(at: CGPoint(x: 176, y: 108), context: &context)
            var robotContext = context
            robotContext.translateBy(x: 52, y: -440)
            robotContext.scaleBy(x: 1.5, y: 1.5)
            RoomPainter.courier(x: 12, y: 0, color: Postal.mint, facing: 1, echo: true, context: &robotContext)
            var second = context
            second.translateBy(x: 232, y: -498)
            second.scaleBy(x: 1.5, y: 1.5)
            RoomPainter.courier(x: 12, y: 0, color: Postal.peach, facing: -1, echo: false, context: &second)
            RoomPainter.drawText("ECHO", at: CGPoint(x: 80, y: 184), size: 9, color: Postal.mint, context: &context)
            RoomPainter.drawText("YOU", at: CGPoint(x: 280, y: 128), size: 9, color: Postal.peach, context: &context)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .accessibilityHidden(true)
    }
}
