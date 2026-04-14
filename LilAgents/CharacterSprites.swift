import AppKit

/// Defines a character's visual identity
struct CharacterDefinition {
    let name: String
    let bodyColor: NSColor
    let accentColor: NSColor
    let characterColor: NSColor // used for popover theming
    let shape: CharacterShape

    enum CharacterShape {
        case blob, robot, ghost, cat, wizard, alien
    }
}

/// Generates walk-cycle sprite frames programmatically using CoreGraphics
class CharacterSprites {

    static let definitions: [CharacterDefinition] = [
        CharacterDefinition(
            name: "Bloop",
            bodyColor: NSColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 1.0),
            accentColor: NSColor(red: 0.2, green: 0.45, blue: 0.8, alpha: 1.0),
            characterColor: NSColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 1.0),
            shape: .blob
        ),
        CharacterDefinition(
            name: "Cog",
            bodyColor: NSColor(red: 0.6, green: 0.65, blue: 0.7, alpha: 1.0),
            accentColor: NSColor(red: 0.3, green: 0.75, blue: 0.95, alpha: 1.0),
            characterColor: NSColor(red: 0.3, green: 0.75, blue: 0.95, alpha: 1.0),
            shape: .robot
        ),
        CharacterDefinition(
            name: "Wisp",
            bodyColor: NSColor(red: 0.85, green: 0.88, blue: 0.95, alpha: 0.85),
            accentColor: NSColor(red: 0.65, green: 0.5, blue: 0.9, alpha: 1.0),
            characterColor: NSColor(red: 0.65, green: 0.5, blue: 0.9, alpha: 1.0),
            shape: .ghost
        ),
        CharacterDefinition(
            name: "Mochi",
            bodyColor: NSColor(red: 1.0, green: 0.6, blue: 0.3, alpha: 1.0),
            accentColor: NSColor(red: 0.85, green: 0.35, blue: 0.15, alpha: 1.0),
            characterColor: NSColor(red: 1.0, green: 0.5, blue: 0.2, alpha: 1.0),
            shape: .cat
        ),
        CharacterDefinition(
            name: "Merlin",
            bodyColor: NSColor(red: 0.45, green: 0.3, blue: 0.7, alpha: 1.0),
            accentColor: NSColor(red: 0.9, green: 0.75, blue: 0.2, alpha: 1.0),
            characterColor: NSColor(red: 0.55, green: 0.35, blue: 0.8, alpha: 1.0),
            shape: .wizard
        ),
        CharacterDefinition(
            name: "Zyx",
            bodyColor: NSColor(red: 0.3, green: 0.85, blue: 0.5, alpha: 1.0),
            accentColor: NSColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1.0),
            characterColor: NSColor(red: 0.3, green: 0.85, blue: 0.5, alpha: 1.0),
            shape: .alien
        ),
    ]

    static let frameWidth: CGFloat = 60
    static let frameHeight: CGFloat = 80
    static let frameCount = 8

    /// Generate all walk-cycle frames for a character definition
    static func generateFrames(for definition: CharacterDefinition) -> [NSImage] {
        var frames: [NSImage] = []
        for i in 0..<frameCount {
            let phase = CGFloat(i) / CGFloat(frameCount) * 2.0 * .pi
            let image = renderFrame(definition: definition, walkPhase: phase, frameIndex: i)
            frames.append(image)
        }
        return frames
    }

    /// Generate a single idle frame (standing still)
    static func generateIdleFrame(for definition: CharacterDefinition) -> NSImage {
        return renderFrame(definition: definition, walkPhase: 0, frameIndex: 0, isIdle: true)
    }

    // MARK: - Rendering

    private static func renderFrame(definition: CharacterDefinition, walkPhase: CGFloat, frameIndex: Int, isIdle: Bool = false) -> NSImage {
        let scale: CGFloat = 2.0 // retina
        let w = frameWidth * scale
        let h = frameHeight * scale

        let image = NSImage(size: NSSize(width: frameWidth, height: frameHeight))
        image.lockFocus()

        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }

        ctx.scaleBy(x: scale, y: scale)
        ctx.clear(CGRect(x: 0, y: 0, width: frameWidth, height: frameHeight))

        // Walk animation: legs move, body bounces slightly
        let legSwing = isIdle ? 0 : sin(walkPhase) * 6.0
        let bodyBounce = isIdle ? sin(CGFloat(frameIndex) * 0.5) * 1.0 : abs(sin(walkPhase)) * 3.0

        switch definition.shape {
        case .blob:
            drawBlob(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        case .robot:
            drawRobot(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        case .ghost:
            drawGhost(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        case .cat:
            drawCat(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        case .wizard:
            drawWizard(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        case .alien:
            drawAlien(ctx: ctx, def: definition, legSwing: legSwing, bounce: bodyBounce)
        }

        image.unlockFocus()
        return image
    }

    // MARK: - Character Shapes

    private static func drawBlob(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 15 + bounce

        // Feet
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 12 + legSwing, y: 4, width: 10, height: 8))
        ctx.fillEllipse(in: CGRect(x: cx + 2 - legSwing, y: 4, width: 10, height: 8))

        // Body (round blob)
        ctx.setFillColor(def.bodyColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 18, y: baseY, width: 36, height: 40))

        // Eyes
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 10, y: baseY + 22, width: 10, height: 12))
        ctx.fillEllipse(in: CGRect(x: cx + 1, y: baseY + 22, width: 10, height: 12))
        ctx.setFillColor(NSColor(red: 0.15, green: 0.15, blue: 0.2, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 6, y: baseY + 24, width: 5, height: 7))
        ctx.fillEllipse(in: CGRect(x: cx + 3, y: baseY + 24, width: 5, height: 7))

        // Pupils (tiny white dots)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 4, y: baseY + 27, width: 2, height: 2))
        ctx.fillEllipse(in: CGRect(x: cx + 5, y: baseY + 27, width: 2, height: 2))

        // Mouth
        ctx.setStrokeColor(def.accentColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 5, y: baseY + 16))
        ctx.addQuadCurve(to: CGPoint(x: cx + 5, y: baseY + 16), control: CGPoint(x: cx, y: baseY + 12))
        ctx.strokePath()

        // Cheeks
        ctx.setFillColor(NSColor(red: 1.0, green: 0.5, blue: 0.5, alpha: 0.3).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 15, y: baseY + 16, width: 8, height: 5))
        ctx.fillEllipse(in: CGRect(x: cx + 7, y: baseY + 16, width: 8, height: 5))
    }

    private static func drawRobot(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 12 + bounce

        // Legs
        ctx.setFillColor(def.bodyColor.cgColor)
        ctx.fill(CGRect(x: cx - 10 + legSwing, y: 2, width: 7, height: 14))
        ctx.fill(CGRect(x: cx + 3 - legSwing, y: 2, width: 7, height: 14))
        // Feet
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fill(CGRect(x: cx - 12 + legSwing, y: 1, width: 11, height: 5))
        ctx.fill(CGRect(x: cx + 1 - legSwing, y: 1, width: 11, height: 5))

        // Body (rectangle with rounded corners)
        ctx.setFillColor(def.bodyColor.cgColor)
        let bodyRect = CGRect(x: cx - 16, y: baseY + 2, width: 32, height: 28)
        let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.addPath(bodyPath)
        ctx.fillPath()

        // Head
        let headRect = CGRect(x: cx - 14, y: baseY + 28, width: 28, height: 24)
        let headPath = CGPath(roundedRect: headRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(headPath)
        ctx.fillPath()

        // Antenna
        ctx.setStrokeColor(def.accentColor.cgColor)
        ctx.setLineWidth(2)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: baseY + 52))
        ctx.addLine(to: CGPoint(x: cx, y: baseY + 58))
        ctx.strokePath()
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 3, y: baseY + 57, width: 6, height: 6))

        // Eyes (LED style)
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 9, y: baseY + 36, width: 8, height: 8))
        ctx.fillEllipse(in: CGRect(x: cx + 1, y: baseY + 36, width: 8, height: 8))
        // Inner glow
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.7).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 7, y: baseY + 38, width: 3, height: 3))
        ctx.fillEllipse(in: CGRect(x: cx + 3, y: baseY + 38, width: 3, height: 3))

        // Mouth (grid)
        ctx.setFillColor(def.accentColor.withAlphaComponent(0.5).cgColor)
        for i in 0..<3 {
            ctx.fill(CGRect(x: cx - 6 + CGFloat(i) * 5, y: baseY + 31, width: 3, height: 3))
        }

        // Chest panel
        ctx.setFillColor(def.accentColor.withAlphaComponent(0.3).cgColor)
        ctx.fill(CGRect(x: cx - 8, y: baseY + 8, width: 16, height: 12))
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 3, y: baseY + 11, width: 6, height: 6))
    }

    private static func drawGhost(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 8 + bounce

        // Wavy bottom (tail)
        ctx.setFillColor(def.bodyColor.cgColor)
        let tailPath = CGMutablePath()
        tailPath.move(to: CGPoint(x: cx - 18, y: baseY + 10))
        // Wavy bottom edge
        let waveOffset = legSwing * 0.5
        for i in 0..<6 {
            let x = cx - 18 + CGFloat(i) * 6
            let y = baseY + (i % 2 == 0 ? 4 + waveOffset : 10 - waveOffset)
            tailPath.addLine(to: CGPoint(x: x, y: y))
        }
        tailPath.addLine(to: CGPoint(x: cx + 18, y: baseY + 10))
        // Body curve
        tailPath.addLine(to: CGPoint(x: cx + 18, y: baseY + 30))
        tailPath.addQuadCurve(to: CGPoint(x: cx - 18, y: baseY + 30), control: CGPoint(x: cx, y: baseY + 60))
        tailPath.closeSubpath()
        ctx.addPath(tailPath)
        ctx.fillPath()

        // Top dome
        ctx.fillEllipse(in: CGRect(x: cx - 18, y: baseY + 24, width: 36, height: 36))

        // Eyes
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 11, y: baseY + 30, width: 11, height: 14))
        ctx.fillEllipse(in: CGRect(x: cx + 1, y: baseY + 30, width: 11, height: 14))
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 7, y: baseY + 32, width: 6, height: 8))
        ctx.fillEllipse(in: CGRect(x: cx + 3, y: baseY + 32, width: 6, height: 8))
        // Pupils
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 5, y: baseY + 36, width: 2, height: 2))
        ctx.fillEllipse(in: CGRect(x: cx + 5, y: baseY + 36, width: 2, height: 2))

        // Mouth (small O)
        ctx.setFillColor(def.accentColor.withAlphaComponent(0.5).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 4, y: baseY + 24, width: 8, height: 6))
    }

    private static func drawCat(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 10 + bounce

        // Tail
        ctx.setStrokeColor(def.bodyColor.cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx + 14, y: baseY + 18))
        ctx.addQuadCurve(to: CGPoint(x: cx + 24, y: baseY + 35 + legSwing * 0.5),
                         control: CGPoint(x: cx + 25, y: baseY + 20))
        ctx.strokePath()

        // Legs
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 12 + legSwing, y: 4, width: 9, height: 7))
        ctx.fillEllipse(in: CGRect(x: cx + 3 - legSwing, y: 4, width: 9, height: 7))
        ctx.setFillColor(def.bodyColor.cgColor)
        ctx.fill(CGRect(x: cx - 10 + legSwing, y: 8, width: 7, height: 10))
        ctx.fill(CGRect(x: cx + 3 - legSwing, y: 8, width: 7, height: 10))

        // Body (oval)
        ctx.setFillColor(def.bodyColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 16, y: baseY + 2, width: 32, height: 26))

        // Head
        ctx.fillEllipse(in: CGRect(x: cx - 15, y: baseY + 24, width: 30, height: 26))

        // Ears (triangles)
        ctx.setFillColor(def.bodyColor.cgColor)
        let leftEar = CGMutablePath()
        leftEar.move(to: CGPoint(x: cx - 14, y: baseY + 44))
        leftEar.addLine(to: CGPoint(x: cx - 8, y: baseY + 56))
        leftEar.addLine(to: CGPoint(x: cx - 3, y: baseY + 44))
        leftEar.closeSubpath()
        ctx.addPath(leftEar)
        ctx.fillPath()

        let rightEar = CGMutablePath()
        rightEar.move(to: CGPoint(x: cx + 3, y: baseY + 44))
        rightEar.addLine(to: CGPoint(x: cx + 8, y: baseY + 56))
        rightEar.addLine(to: CGPoint(x: cx + 14, y: baseY + 44))
        rightEar.closeSubpath()
        ctx.addPath(rightEar)
        ctx.fillPath()

        // Inner ears
        ctx.setFillColor(NSColor(red: 1.0, green: 0.6, blue: 0.6, alpha: 0.5).cgColor)
        let leftInner = CGMutablePath()
        leftInner.move(to: CGPoint(x: cx - 12, y: baseY + 44))
        leftInner.addLine(to: CGPoint(x: cx - 8, y: baseY + 52))
        leftInner.addLine(to: CGPoint(x: cx - 5, y: baseY + 44))
        leftInner.closeSubpath()
        ctx.addPath(leftInner)
        ctx.fillPath()

        let rightInner = CGMutablePath()
        rightInner.move(to: CGPoint(x: cx + 5, y: baseY + 44))
        rightInner.addLine(to: CGPoint(x: cx + 8, y: baseY + 52))
        rightInner.addLine(to: CGPoint(x: cx + 12, y: baseY + 44))
        rightInner.closeSubpath()
        ctx.addPath(rightInner)
        ctx.fillPath()

        // Eyes
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 10, y: baseY + 32, width: 9, height: 10))
        ctx.fillEllipse(in: CGRect(x: cx + 1, y: baseY + 32, width: 9, height: 10))
        // Pupils (cat-slit style)
        ctx.setFillColor(NSColor(red: 0.15, green: 0.15, blue: 0.2, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 6, y: baseY + 33, width: 3, height: 8))
        ctx.fillEllipse(in: CGRect(x: cx + 4, y: baseY + 33, width: 3, height: 8))

        // Nose
        ctx.setFillColor(NSColor(red: 1.0, green: 0.5, blue: 0.5, alpha: 1.0).cgColor)
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: cx - 2, y: baseY + 31))
        nose.addLine(to: CGPoint(x: cx, y: baseY + 28))
        nose.addLine(to: CGPoint(x: cx + 2, y: baseY + 31))
        nose.closeSubpath()
        ctx.addPath(nose)
        ctx.fillPath()

        // Whiskers
        ctx.setStrokeColor(def.accentColor.cgColor)
        ctx.setLineWidth(0.8)
        for side: CGFloat in [-1, 1] {
            for offset: CGFloat in [-2, 0, 2] {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: cx + side * 5, y: baseY + 30))
                ctx.addLine(to: CGPoint(x: cx + side * 18, y: baseY + 29 + offset))
                ctx.strokePath()
            }
        }
    }

    private static func drawWizard(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 8 + bounce

        // Feet
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 12 + legSwing, y: 3, width: 10, height: 7))
        ctx.fillEllipse(in: CGRect(x: cx + 2 - legSwing, y: 3, width: 10, height: 7))

        // Robe body
        ctx.setFillColor(def.bodyColor.cgColor)
        let robe = CGMutablePath()
        robe.move(to: CGPoint(x: cx - 16, y: baseY + 6))
        robe.addLine(to: CGPoint(x: cx - 12, y: baseY + 32))
        robe.addLine(to: CGPoint(x: cx + 12, y: baseY + 32))
        robe.addLine(to: CGPoint(x: cx + 16, y: baseY + 6))
        robe.closeSubpath()
        ctx.addPath(robe)
        ctx.fillPath()

        // Head
        ctx.fillEllipse(in: CGRect(x: cx - 12, y: baseY + 28, width: 24, height: 22))

        // Hat
        ctx.setFillColor(def.bodyColor.cgColor)
        let hat = CGMutablePath()
        hat.move(to: CGPoint(x: cx - 15, y: baseY + 44))
        hat.addLine(to: CGPoint(x: cx, y: baseY + 70))
        hat.addLine(to: CGPoint(x: cx + 15, y: baseY + 44))
        hat.closeSubpath()
        ctx.addPath(hat)
        ctx.fillPath()

        // Hat brim
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 16, y: baseY + 42, width: 32, height: 6))

        // Star on hat
        ctx.setFillColor(def.accentColor.cgColor)
        drawStar(ctx: ctx, center: CGPoint(x: cx, y: baseY + 55), radius: 4, points: 5)

        // Eyes
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 8, y: baseY + 34, width: 8, height: 10))
        ctx.fillEllipse(in: CGRect(x: cx + 1, y: baseY + 34, width: 8, height: 10))
        ctx.setFillColor(NSColor(red: 0.15, green: 0.15, blue: 0.2, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 5, y: baseY + 35, width: 4, height: 6))
        ctx.fillEllipse(in: CGRect(x: cx + 3, y: baseY + 35, width: 4, height: 6))

        // Beard
        ctx.setFillColor(NSColor(white: 0.9, alpha: 0.8).cgColor)
        let beard = CGMutablePath()
        beard.move(to: CGPoint(x: cx - 8, y: baseY + 30))
        beard.addQuadCurve(to: CGPoint(x: cx + 8, y: baseY + 30), control: CGPoint(x: cx, y: baseY + 18))
        beard.closeSubpath()
        ctx.addPath(beard)
        ctx.fillPath()

        // Belt/sash
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fill(CGRect(x: cx - 13, y: baseY + 16, width: 26, height: 3))
    }

    private static func drawAlien(ctx: CGContext, def: CharacterDefinition, legSwing: CGFloat, bounce: CGFloat) {
        let cx: CGFloat = 30, baseY: CGFloat = 10 + bounce

        // Legs (thin)
        ctx.setStrokeColor(def.bodyColor.cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 6, y: baseY + 6))
        ctx.addLine(to: CGPoint(x: cx - 10 + legSwing, y: 4))
        ctx.strokePath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx + 6, y: baseY + 6))
        ctx.addLine(to: CGPoint(x: cx + 10 - legSwing, y: 4))
        ctx.strokePath()

        // Feet (small circles)
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 13 + legSwing, y: 2, width: 7, height: 5))
        ctx.fillEllipse(in: CGRect(x: cx + 6 - legSwing, y: 2, width: 7, height: 5))

        // Body (small oval)
        ctx.setFillColor(def.bodyColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 12, y: baseY + 4, width: 24, height: 22))

        // Head (big dome)
        ctx.fillEllipse(in: CGRect(x: cx - 17, y: baseY + 22, width: 34, height: 34))

        // Eyes (huge alien eyes)
        ctx.setFillColor(NSColor.black.cgColor)
        // Left eye
        ctx.saveGState()
        ctx.translateBy(x: cx - 10, y: baseY + 32)
        ctx.scaleBy(x: 1.0, y: 1.4)
        ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: 10, height: 10))
        ctx.restoreGState()
        // Right eye
        ctx.saveGState()
        ctx.translateBy(x: cx + 1, y: baseY + 32)
        ctx.scaleBy(x: 1.0, y: 1.4)
        ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: 10, height: 10))
        ctx.restoreGState()

        // Eye shine
        ctx.setFillColor(def.accentColor.withAlphaComponent(0.6).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 7, y: baseY + 40, width: 4, height: 5))
        ctx.fillEllipse(in: CGRect(x: cx + 4, y: baseY + 40, width: 4, height: 5))

        // Mouth (tiny)
        ctx.setFillColor(def.accentColor.withAlphaComponent(0.4).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 2, y: baseY + 28, width: 4, height: 3))

        // Antennae
        ctx.setStrokeColor(def.bodyColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 8, y: baseY + 52))
        ctx.addQuadCurve(to: CGPoint(x: cx - 14, y: baseY + 62),
                         control: CGPoint(x: cx - 15, y: baseY + 55))
        ctx.strokePath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx + 8, y: baseY + 52))
        ctx.addQuadCurve(to: CGPoint(x: cx + 14, y: baseY + 62),
                         control: CGPoint(x: cx + 15, y: baseY + 55))
        ctx.strokePath()

        // Antenna tips
        ctx.setFillColor(def.accentColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 17, y: baseY + 60, width: 5, height: 5))
        ctx.fillEllipse(in: CGRect(x: cx + 12, y: baseY + 60, width: 5, height: 5))
    }

    // MARK: - Helpers

    private static func drawStar(ctx: CGContext, center: CGPoint, radius: CGFloat, points: Int) {
        let path = CGMutablePath()
        let innerRadius = radius * 0.4
        for i in 0..<(points * 2) {
            let angle = CGFloat(i) * .pi / CGFloat(points) - .pi / 2
            let r = i % 2 == 0 ? radius : innerRadius
            let x = center.x + cos(angle) * r
            let y = center.y + sin(angle) * r
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
    }
}
