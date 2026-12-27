import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation

// MARK: - Config

let width = 1920
let height = 1080
let fps: Int32 = 60
let duration: Double = 20.5
let totalFrames = Int(duration * Double(fps))
let sampleRate: Double = 48_000

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let projectDir: URL = {
    let fromExec = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    let candidate = fromExec.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png").path
    if FileManager.default.fileExists(atPath: candidate) {
        return fromExec
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()
let iconPath = projectDir.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png").path
let outputURL = projectDir.appendingPathComponent("build/EdgeTouch-Promo.mp4")

// Colors
let colGreen  = NSColor(srgbRed: 0.204, green: 0.780, blue: 0.349, alpha: 1.0) // #34C759
let colBlue   = NSColor(srgbRed: 0.039, green: 0.518, blue: 1.000, alpha: 1.0) // #0A84FF
let colAmber  = NSColor(srgbRed: 1.000, green: 0.722, blue: 0.000, alpha: 1.0) // #FFB800
let colPurple = NSColor(srgbRed: 0.749, green: 0.353, blue: 0.949, alpha: 1.0) // #BF5AF2

// MARK: - Easing Helpers

@inline(__always) func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }
@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func easeOutCubic(_ t: Double) -> Double {
    let u = 1.0 - clamp01(t)
    return 1.0 - u * u * u
}
@inline(__always) func easeInOutCubic(_ t: Double) -> Double {
    let x = clamp01(t)
    return x < 0.5 ? 4.0 * x * x * x : 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0
}
@inline(__always) func springOut(_ t: Double) -> Double {
    let x = clamp01(t)
    if x == 0 || x == 1 { return x }
    return 1.0 - exp(-6.5 * x) * cos(8.0 * x)
}
@inline(__always) func windowAlpha(_ t: Double, start: Double, end: Double, fadeIn: Double = 0.35, fadeOut: Double = 0.35) -> Double {
    if t < start || t > end { return 0.0 }
    let aIn = fadeIn > 0 ? easeOutCubic((t - start) / fadeIn) : 1.0
    let aOut = fadeOut > 0 ? easeOutCubic((end - t) / fadeOut) : 1.0
    return min(aIn, aOut)
}

// MARK: - Load Assets & SF Symbols

guard let iconNSImage = NSImage(contentsOfFile: iconPath) else {
    fputs("Error: App icon not found at \(iconPath)\n", stderr)
    exit(1)
}
var iconRect = CGRect(origin: .zero, size: iconNSImage.size)
guard let appIconCG = iconNSImage.cgImage(forProposedRect: &iconRect, context: nil, hints: nil) else {
    fputs("Error: Failed to convert icon to CGImage\n", stderr)
    exit(1)
}

func makeFont(size: CGFloat, weight: NSFont.Weight, rounded: Bool = false, monospacedDigits: Bool = false) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    var descriptor = base.fontDescriptor
    if rounded, let r = descriptor.withDesign(.rounded) {
        descriptor = r
    }
    if monospacedDigits {
        let feature: [NSFontDescriptor.FeatureKey: Int] = [
            .typeIdentifier: kNumberSpacingType,
            .selectorIdentifier: kMonospacedNumbersSelector
        ]
        descriptor = descriptor.addingAttributes([.featureSettings: [feature]])
    }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

func drawCenteredText(
    _ text: String,
    centerX: CGFloat,
    centerY: CGFloat,
    font: NSFont,
    color: NSColor,
    kern: CGFloat = 0,
    alpha: Double = 1.0
) {
    guard alpha > 0.002 else { return }
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color.withAlphaComponent(color.alphaComponent * CGFloat(alpha)),
        .kern: kern
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    let size = attrStr.size()
    let origin = CGPoint(x: centerX - size.width / 2.0, y: centerY - size.height / 2.0)
    attrStr.draw(at: origin)
}

func drawLeftText(
    _ text: String,
    x: CGFloat,
    centerY: CGFloat,
    font: NSFont,
    color: NSColor,
    alpha: Double = 1.0
) {
    guard alpha > 0.002 else { return }
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color.withAlphaComponent(color.alphaComponent * CGFloat(alpha))
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    let size = attrStr.size()
    attrStr.draw(at: CGPoint(x: x, y: centerY - size.height / 2.0))
}

func drawRightText(
    _ text: String,
    rightX: CGFloat,
    centerY: CGFloat,
    font: NSFont,
    color: NSColor,
    alpha: Double = 1.0
) {
    guard alpha > 0.002 else { return }
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color.withAlphaComponent(color.alphaComponent * CGFloat(alpha))
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    let size = attrStr.size()
    attrStr.draw(at: CGPoint(x: rightX - size.width, y: centerY - size.height / 2.0))
}

func drawSFSymbol(
    _ name: String,
    center: CGPoint,
    pointSize: CGFloat,
    weight: NSFont.Weight = .semibold,
    color: NSColor,
    alpha: Double = 1.0
) {
    guard alpha > 0.002,
          let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color.withAlphaComponent(CGFloat(alpha))]))
    guard let img = base.withSymbolConfiguration(cfg) else { return }
    let sz = img.size
    let rect = CGRect(x: center.x - sz.width / 2.0, y: center.y - sz.height / 2.0, width: sz.width, height: sz.height)
    img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: CGFloat(alpha))
}

func drawRadialGlow(ctx: CGContext, center: CGPoint, radius: CGFloat, color: NSColor, alpha: Double) {
    guard alpha > 0.001, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
    let colors = [
        color.withAlphaComponent(CGFloat(alpha)).cgColor,
        color.withAlphaComponent(CGFloat(alpha * 0.35)).cgColor,
        color.withAlphaComponent(0.0).cgColor
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.42, 1.0]
    guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: locations) else { return }
    ctx.drawRadialGradient(
        grad,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: radius,
        options: [.drawsAfterEndLocation]
    )
}

func fillRoundedRect(ctx: CGContext, rect: CGRect, radius: CGFloat, color: NSColor) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
}

func strokeRoundedRect(ctx: CGContext, rect: CGRect, radius: CGFloat, color: NSColor, lineWidth: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.setStrokeColor(color.cgColor)
    ctx.setLineWidth(lineWidth)
    ctx.strokePath()
}

func drawLinearGradientRoundedRect(
    ctx: CGContext,
    rect: CGRect,
    radius: CGFloat,
    colors: [NSColor],
    start: CGPoint,
    end: CGPoint
) {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let cgColors = colors.map(\.cgColor) as CFArray
    if let grad = CGGradient(colorsSpace: space, colors: cgColors, locations: nil) {
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    ctx.restoreGState()
}

// MARK: - Shared Scene Components

func drawBackground(ctx: CGContext, t: Double, accentColor: NSColor, accentStrength: Double) {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
    let topCol = NSColor(srgbRed: 0.024, green: 0.027, blue: 0.043, alpha: 1.0).cgColor
    let botCol = NSColor(srgbRed: 0.055, green: 0.067, blue: 0.102, alpha: 1.0).cgColor
    if let grad = CGGradient(colorsSpace: space, colors: [botCol, topCol] as CFArray, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: width / 2, y: 0),
            end: CGPoint(x: width / 2, y: height),
            options: []
        )
    }

    // Subtle moving aurora ambient glow
    let driftX = CGFloat(sin(t * 0.45) * 90.0)
    let driftY = CGFloat(cos(t * 0.35) * 50.0)
    drawRadialGlow(
        ctx: ctx,
        center: CGPoint(x: CGFloat(width) * 0.5 + driftX, y: CGFloat(height) * 0.54 + driftY),
        radius: 820,
        color: accentColor,
        alpha: 0.14 * accentStrength
    )

    // Subtle opposite corner cool sheen
    drawRadialGlow(
        ctx: ctx,
        center: CGPoint(x: CGFloat(width) * 0.22 - driftX * 0.4, y: CGFloat(height) * 0.25),
        radius: 560,
        color: colBlue,
        alpha: 0.05
    )
    drawRadialGlow(
        ctx: ctx,
        center: CGPoint(x: CGFloat(width) * 0.80 + driftX * 0.3, y: CGFloat(height) * 0.78),
        radius: 520,
        color: colPurple,
        alpha: 0.045
    )
}

func drawTrackpad(
    ctx: CGContext,
    rect: CGRect,
    activeEdge: Int, // 0=none, 1=right(green), 2=left(blue), 3=top(amber), 4=bottom(purple), 5=all
    touchNormalized: CGPoint?,
    touchColor: NSColor?,
    alpha: Double,
    pulsePhase: Double
) {
    guard alpha > 0.002 else { return }
    ctx.saveGState()
    ctx.setAlpha(CGFloat(alpha))

    // Outer anodized MacBook recess + depth shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 55, color: NSColor.black.withAlphaComponent(0.65).cgColor)
    let recess = rect.insetBy(dx: -12, dy: -12)
    drawLinearGradientRoundedRect(
        ctx: ctx,
        rect: recess,
        radius: 40,
        colors: [
            NSColor(srgbRed: 0.22, green: 0.23, blue: 0.26, alpha: 1.0),
            NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0)
        ],
        start: CGPoint(x: recess.midX, y: recess.maxY),
        end: CGPoint(x: recess.midX, y: recess.minY)
    )
    ctx.restoreGState()

    // Glass trackpad surface
    drawLinearGradientRoundedRect(
        ctx: ctx,
        rect: rect,
        radius: 30,
        colors: [
            NSColor(srgbRed: 0.125, green: 0.130, blue: 0.150, alpha: 1.0),
            NSColor(srgbRed: 0.075, green: 0.078, blue: 0.092, alpha: 1.0)
        ],
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY)
    )

    // Clip edge-band highlights inside trackpad surface
    let trackpadPath = CGPath(roundedRect: rect, cornerWidth: 30, cornerHeight: 30, transform: nil)
    ctx.saveGState()
    ctx.addPath(trackpadPath)
    ctx.clip()

    let bandW = rect.width * 0.12
    let bandH = rect.height * 0.12
    let pulse = 0.85 + 0.15 * sin(pulsePhase)

    let rightOn = (activeEdge == 1 || activeEdge == 5)
    let leftOn  = (activeEdge == 2 || activeEdge == 5)
    let topOn   = (activeEdge == 3 || activeEdge == 5)
    let botOn   = (activeEdge == 4 || activeEdge == 5)

    // Subtle zone fills
    fillRoundedRect(
        ctx: ctx,
        rect: CGRect(x: rect.maxX - bandW, y: rect.minY, width: bandW, height: rect.height),
        radius: 0,
        color: colGreen.withAlphaComponent(rightOn ? 0.18 * pulse : 0.035)
    )
    fillRoundedRect(
        ctx: ctx,
        rect: CGRect(x: rect.minX, y: rect.minY, width: bandW, height: rect.height),
        radius: 0,
        color: colBlue.withAlphaComponent(leftOn ? 0.18 * pulse : 0.035)
    )
    fillRoundedRect(
        ctx: ctx,
        rect: CGRect(x: rect.minX, y: rect.maxY - bandH, width: rect.width, height: bandH),
        radius: 0,
        color: colAmber.withAlphaComponent(topOn ? 0.18 * pulse : 0.035)
    )
    fillRoundedRect(
        ctx: ctx,
        rect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: bandH),
        radius: 0,
        color: colPurple.withAlphaComponent(botOn ? 0.18 * pulse : 0.035)
    )

    // Glowing edge slider rails
    func drawRail(r: CGRect, c: NSColor, on: Bool) {
        ctx.saveGState()
        if on {
            ctx.setShadow(offset: .zero, blur: 20, color: c.withAlphaComponent(0.85 * pulse).cgColor)
        }
        fillRoundedRect(ctx: ctx, rect: r, radius: min(r.width, r.height) / 2.0, color: c.withAlphaComponent(on ? 0.95 : 0.22))
        ctx.restoreGState()
    }

    drawRail(r: CGRect(x: rect.maxX - 30, y: rect.midY - rect.height * 0.27, width: 10, height: rect.height * 0.54), c: colGreen, on: rightOn)
    drawRail(r: CGRect(x: rect.minX + 20, y: rect.midY - rect.height * 0.27, width: 10, height: rect.height * 0.54), c: colBlue, on: leftOn)
    drawRail(r: CGRect(x: rect.midX - rect.width * 0.27, y: rect.maxY - 30, width: rect.width * 0.54, height: 10), c: colAmber, on: topOn)
    drawRail(r: CGRect(x: rect.midX - rect.width * 0.27, y: rect.minY + 20, width: rect.width * 0.54, height: 10), c: colPurple, on: botOn)

    // Specular subtle top glass diagonal sheen
    drawLinearGradientRoundedRect(
        ctx: ctx,
        rect: CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height * 0.5),
        radius: 0,
        colors: [
            NSColor.white.withAlphaComponent(0.055),
            NSColor.white.withAlphaComponent(0.0)
        ],
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.midY)
    )

    // Active fingertip glowing touch orb
    if let norm = touchNormalized, let tc = touchColor {
        let pt = CGPoint(x: rect.minX + rect.width * norm.x, y: rect.minY + rect.height * norm.y)
        drawRadialGlow(ctx: ctx, center: pt, radius: 95, color: tc, alpha: 0.55)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 18, color: tc.cgColor)
        fillRoundedRect(ctx: ctx, rect: CGRect(x: pt.x - 24, y: pt.y - 24, width: 48, height: 48), radius: 24, color: NSColor.white.withAlphaComponent(0.28))
        ctx.restoreGState()
        strokeRoundedRect(ctx: ctx, rect: CGRect(x: pt.x - 24, y: pt.y - 24, width: 48, height: 48), radius: 24, color: NSColor.white.withAlphaComponent(0.88), lineWidth: 2.2)
        fillRoundedRect(ctx: ctx, rect: CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20), radius: 10, color: NSColor.white.withAlphaComponent(0.95))
    }

    ctx.restoreGState() // unclip trackpad

    // Inner specular bevel border
    strokeRoundedRect(ctx: ctx, rect: rect, radius: 30, color: NSColor.white.withAlphaComponent(0.22), lineWidth: 1.5)
    ctx.restoreGState()
}

func drawVerticalGlassHUD(
    ctx: CGContext,
    rect: CGRect,
    accent: NSColor,
    symbol: String,
    value: Double,
    percentText: String,
    alpha: Double
) {
    guard alpha > 0.002 else { return }
    let r: CGFloat = rect.width * 0.44
    ctx.saveGState()
    ctx.setAlpha(CGFloat(alpha))

    // Ambient shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: NSColor.black.withAlphaComponent(0.55).cgColor)
    drawLinearGradientRoundedRect(
        ctx: ctx,
        rect: rect,
        radius: r,
        colors: [
            NSColor.white.withAlphaComponent(0.20).blended(withFraction: 0.14, of: accent) ?? NSColor.white.withAlphaComponent(0.20),
            NSColor.white.withAlphaComponent(0.08).blended(withFraction: 0.10, of: accent) ?? NSColor.white.withAlphaComponent(0.08)
        ],
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY)
    )
    ctx.restoreGState()

    // Specular 1.5px glass rim
    strokeRoundedRect(ctx: ctx, rect: rect, radius: r, color: NSColor.white.withAlphaComponent(0.42), lineWidth: 1.5)

    // Percentage readout
    drawCenteredText(
        percentText,
        centerX: rect.midX,
        centerY: rect.maxY - 38,
        font: makeFont(size: 20, weight: .semibold, rounded: true, monospacedDigits: true),
        color: .white,
        alpha: 0.96
    )

    // Bar track
    let barW: CGFloat = 16
    let barH: CGFloat = rect.height - 134
    let barRect = CGRect(x: rect.midX - barW / 2, y: rect.minY + 68, width: barW, height: barH)
    fillRoundedRect(ctx: ctx, rect: barRect, radius: barW / 2, color: NSColor.white.withAlphaComponent(0.18))

    // Filled bar with glow
    let fillH = max(barW, barH * CGFloat(clamp01(value)))
    let fillRect = CGRect(x: barRect.minX, y: barRect.minY, width: barW, height: fillH)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 14, color: accent.withAlphaComponent(0.75).cgColor)
    fillRoundedRect(ctx: ctx, rect: fillRect, radius: barW / 2, color: accent)
    ctx.restoreGState()

    // SF Symbol
    drawSFSymbol(symbol, center: CGPoint(x: rect.midX, y: rect.minY + 34), pointSize: 28, weight: .semibold, color: accent, alpha: 1.0)

    ctx.restoreGState()
}

func drawHorizontalGlassHUD(
    ctx: CGContext,
    rect: CGRect,
    accent: NSColor,
    symbol: String,
    title: String,
    valueText: String,
    subtitle: String?,
    value: Double,
    alpha: Double
) {
    guard alpha > 0.002 else { return }
    let r: CGFloat = 34
    ctx.saveGState()
    ctx.setAlpha(CGFloat(alpha))

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: NSColor.black.withAlphaComponent(0.55).cgColor)
    drawLinearGradientRoundedRect(
        ctx: ctx,
        rect: rect,
        radius: r,
        colors: [
            NSColor.white.withAlphaComponent(0.20).blended(withFraction: 0.14, of: accent) ?? NSColor.white.withAlphaComponent(0.20),
            NSColor.white.withAlphaComponent(0.08).blended(withFraction: 0.10, of: accent) ?? NSColor.white.withAlphaComponent(0.08)
        ],
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY)
    )
    ctx.restoreGState()

    strokeRoundedRect(ctx: ctx, rect: rect, radius: r, color: NSColor.white.withAlphaComponent(0.42), lineWidth: 1.5)

    // Circular icon badge
    let badgeCenter = CGPoint(x: rect.minX + 54, y: rect.midY)
    fillRoundedRect(ctx: ctx, rect: CGRect(x: badgeCenter.x - 30, y: badgeCenter.y - 30, width: 60, height: 60), radius: 30, color: accent.withAlphaComponent(0.22))
    strokeRoundedRect(ctx: ctx, rect: CGRect(x: badgeCenter.x - 30, y: badgeCenter.y - 30, width: 60, height: 60), radius: 30, color: accent.withAlphaComponent(0.45), lineWidth: 1.2)
    drawSFSymbol(symbol, center: badgeCenter, pointSize: 25, weight: .semibold, color: accent, alpha: 1.0)

    let leftX = rect.minX + 104
    let rightX = rect.maxX - 30
    let barW = rightX - leftX

    if let subtitle {
        drawLeftText(title, x: leftX, centerY: rect.maxY - 30, font: makeFont(size: 17, weight: .medium), color: NSColor.white.withAlphaComponent(0.68))
        drawRightText(valueText, rightX: rightX, centerY: rect.maxY - 30, font: makeFont(size: 19, weight: .semibold, rounded: true, monospacedDigits: true), color: .white)

        let barRect = CGRect(x: leftX, y: rect.midY - 5, width: barW, height: 11)
        fillRoundedRect(ctx: ctx, rect: barRect, radius: 5.5, color: NSColor.white.withAlphaComponent(0.18))
        let fillW = max(11, barW * CGFloat(clamp01(value)))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 12, color: accent.withAlphaComponent(0.7).cgColor)
        fillRoundedRect(ctx: ctx, rect: CGRect(x: barRect.minX, y: barRect.minY, width: fillW, height: 11), radius: 5.5, color: accent)
        ctx.restoreGState()

        drawLeftText(subtitle, x: leftX, centerY: rect.minY + 28, font: makeFont(size: 15.5, weight: .medium, monospacedDigits: true), color: NSColor.white.withAlphaComponent(0.65))
    } else {
        drawLeftText(title, x: leftX, centerY: rect.maxY - 33, font: makeFont(size: 18, weight: .medium), color: NSColor.white.withAlphaComponent(0.68))
        drawRightText(valueText, rightX: rightX, centerY: rect.maxY - 33, font: makeFont(size: 21, weight: .semibold, rounded: true, monospacedDigits: true), color: .white)

        let barRect = CGRect(x: leftX, y: rect.minY + 30, width: barW, height: 12)
        fillRoundedRect(ctx: ctx, rect: barRect, radius: 6, color: NSColor.white.withAlphaComponent(0.18))
        let fillW = max(12, barW * CGFloat(clamp01(value)))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 12, color: accent.withAlphaComponent(0.7).cgColor)
        fillRoundedRect(ctx: ctx, rect: CGRect(x: barRect.minX, y: barRect.minY, width: fillW, height: 12), radius: 6, color: accent)
        ctx.restoreGState()
    }

    ctx.restoreGState()
}

func formatMMSS(_ seconds: Double) -> String {
    let total = max(0, Int(round(seconds)))
    return String(format: "%d:%02d", total / 60, total % 60)
}

// MARK: - Frame Renderer

func renderFrame(ctx: CGContext, t: Double) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // Determine dominant ambient accent color for smooth background mood transitions
    let bgColor: NSColor
    let bgStrength: Double
    if t < 3.5 {
        bgColor = colBlue
        bgStrength = 0.9
    } else if t < 6.8 {
        bgColor = colGreen
        bgStrength = 1.0
    } else if t < 10.0 {
        bgColor = colBlue
        bgStrength = 1.0 + 0.55 * easeInOutCubic((t - 7.1) / 2.2)
    } else if t < 13.0 {
        bgColor = colAmber
        bgStrength = 1.0
    } else if t < 16.4 {
        bgColor = colPurple
        bgStrength = 1.0
    } else {
        bgColor = colBlue
        bgStrength = 0.65
    }

    drawBackground(ctx: ctx, t: t, accentColor: bgColor, accentStrength: bgStrength)

    // SCENE 1 (0.0 – 3.5s): Hero Reveal
    if t <= 3.7 {
        let a = windowAlpha(t, start: 0.0, end: 3.55, fadeIn: 0.65, fadeOut: 0.45)
        let scale = lerp(0.86, 1.0, springOut(t / 1.1))
        let iconSize = CGFloat(250.0 * scale)
        let centerY: CGFloat = 610

        drawRadialGlow(ctx: ctx, center: CGPoint(x: 960, y: centerY), radius: 340, color: colBlue, alpha: 0.20 * a)
        drawRadialGlow(ctx: ctx, center: CGPoint(x: 1030, y: centerY - 20), radius: 260, color: colGreen, alpha: 0.12 * a)
        drawRadialGlow(ctx: ctx, center: CGPoint(x: 910, y: centerY - 40), radius: 240, color: colPurple, alpha: 0.12 * a)

        ctx.saveGState()
        ctx.setAlpha(CGFloat(a))
        ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 50, color: NSColor.black.withAlphaComponent(0.6).cgColor)
        ctx.draw(appIconCG, in: CGRect(x: 960 - iconSize / 2, y: centerY - iconSize / 2, width: iconSize, height: iconSize))
        ctx.restoreGState()

        let titleAlpha = windowAlpha(t, start: 0.35, end: 3.55, fadeIn: 0.55, fadeOut: 0.4)
        let titleLift = CGFloat((1.0 - easeOutCubic((t - 0.35) / 0.6)) * 22.0)
        drawCenteredText(
            "EdgeTouch",
            centerX: 960,
            centerY: 405 - titleLift,
            font: makeFont(size: 82, weight: .bold),
            color: .white,
            kern: -1.6,
            alpha: titleAlpha
        )

        let subAlpha = windowAlpha(t, start: 0.65, end: 3.55, fadeIn: 0.55, fadeOut: 0.4)
        drawCenteredText(
            "Trackpad'inizin dört kenarı, yeniden tasarlandı.",
            centerX: 960,
            centerY: 332 - titleLift * 0.6,
            font: makeFont(size: 31, weight: .regular),
            color: NSColor.white.withAlphaComponent(0.76),
            alpha: subAlpha
        )
    }

    // Standard trackpad rect for Scenes 2–5
    let trackpadW: CGFloat = 720
    let trackpadH: CGFloat = 452
    let demoTrackpadRect = CGRect(x: 960 - trackpadW / 2, y: 246, width: trackpadW, height: trackpadH)

    // SCENE 2 (3.5 – 6.8s): Right Edge · Volume
    if t >= 3.3 && t <= 7.0 {
        let a = windowAlpha(t, start: 3.4, end: 6.85, fadeIn: 0.4, fadeOut: 0.35)
        let slide = easeInOutCubic((t - 3.95) / 2.2)
        let touchY = lerp(0.18, 0.84, slide)
        let volVal = lerp(0.24, 0.86, slide)

        drawCenteredText(
            "Sağ Kenar  ·  Ses Seviyesi",
            centerX: 960,
            centerY: 882,
            font: makeFont(size: 52, weight: .semibold),
            color: .white,
            kern: -0.8,
            alpha: a
        )
        drawCenteredText(
            "CoreAudio  ·  Anlık ve akıcı sistem sesi kontrolü",
            centerX: 960,
            centerY: 822,
            font: makeFont(size: 24, weight: .regular),
            color: NSColor.white.withAlphaComponent(0.68),
            alpha: a
        )

        drawTrackpad(
            ctx: ctx,
            rect: demoTrackpadRect,
            activeEdge: 1,
            touchNormalized: CGPoint(x: 0.94, y: CGFloat(touchY)),
            touchColor: colGreen,
            alpha: a,
            pulsePhase: t * 3.5
        )

        let hudRect = CGRect(x: demoTrackpadRect.maxX + 64, y: demoTrackpadRect.midY - 165, width: 108, height: 330)
        drawVerticalGlassHUD(
            ctx: ctx,
            rect: hudRect,
            accent: colGreen,
            symbol: "speaker.wave.3.fill",
            value: volVal,
            percentText: "\(Int(round(volVal * 100)))%",
            alpha: a * easeOutCubic((t - 3.55) / 0.35)
        )
    }

    // SCENE 3 (6.8 – 10.0s): Left Edge · Display Brightness
    if t >= 6.6 && t <= 10.2 {
        let a = windowAlpha(t, start: 6.75, end: 10.05, fadeIn: 0.4, fadeOut: 0.35)
        let slide = easeInOutCubic((t - 7.2) / 2.2)
        let touchY = lerp(0.20, 0.85, slide)
        let brightVal = lerp(0.30, 0.94, slide)

        drawCenteredText(
            "Sol Kenar  ·  Ekran Parlaklığı",
            centerX: 960,
            centerY: 882,
            font: makeFont(size: 52, weight: .semibold),
            color: .white,
            kern: -0.8,
            alpha: a
        )
        drawCenteredText(
            "Apple Silicon  ·  Dahili ekran parlaklığını hassas ayarlayın",
            centerX: 960,
            centerY: 822,
            font: makeFont(size: 24, weight: .regular),
            color: NSColor.white.withAlphaComponent(0.68),
            alpha: a
        )

        drawTrackpad(
            ctx: ctx,
            rect: demoTrackpadRect,
            activeEdge: 2,
            touchNormalized: CGPoint(x: 0.06, y: CGFloat(touchY)),
            touchColor: colBlue,
            alpha: a,
            pulsePhase: t * 3.5
        )

        let hudRect = CGRect(x: demoTrackpadRect.minX - 172, y: demoTrackpadRect.midY - 165, width: 108, height: 330)
        drawVerticalGlassHUD(
            ctx: ctx,
            rect: hudRect,
            accent: colBlue,
            symbol: "sun.max.fill",
            value: brightVal,
            percentText: "\(Int(round(brightVal * 100)))%",
            alpha: a * easeOutCubic((t - 6.9) / 0.35)
        )
    }

    // SCENE 4 (10.0 – 13.0s): Top Edge · Keyboard Backlight
    if t >= 9.8 && t <= 13.2 {
        let a = windowAlpha(t, start: 9.95, end: 13.05, fadeIn: 0.4, fadeOut: 0.35)
        let slide = easeInOutCubic((t - 10.35) / 2.0)
        let touchX = lerp(0.18, 0.84, slide)
        let kbVal = lerp(0.18, 0.90, slide)

        drawCenteredText(
            "Üst Kenar  ·  Klavye Işığı",
            centerX: 960,
            centerY: 912,
            font: makeFont(size: 52, weight: .semibold),
            color: .white,
            kern: -0.8,
            alpha: a
        )
        drawCenteredText(
            "CoreBrightness  ·  Pürüzsüz klavye LED kontrolü",
            centerX: 960,
            centerY: 852,
            font: makeFont(size: 24, weight: .regular),
            color: NSColor.white.withAlphaComponent(0.68),
            alpha: a
        )

        let topPad = CGRect(x: 960 - trackpadW / 2, y: 170, width: trackpadW, height: trackpadH)
        drawTrackpad(
            ctx: ctx,
            rect: topPad,
            activeEdge: 3,
            touchNormalized: CGPoint(x: CGFloat(touchX), y: 0.93),
            touchColor: colAmber,
            alpha: a,
            pulsePhase: t * 3.5
        )

        let hudRect = CGRect(x: 960 - 250, y: topPad.maxY + 42, width: 500, height: 112)
        drawHorizontalGlassHUD(
            ctx: ctx,
            rect: hudRect,
            accent: colAmber,
            symbol: "light.max",
            title: "Klavye Işığı",
            valueText: "\(Int(round(kbVal * 100)))%",
            subtitle: nil,
            value: kbVal,
            alpha: a * easeOutCubic((t - 10.1) / 0.35)
        )
    }

    // SCENE 5 (13.0 – 16.4s): Bottom Edge · Universal Media Scrub
    if t >= 12.8 && t <= 16.6 {
        let a = windowAlpha(t, start: 12.95, end: 16.45, fadeIn: 0.4, fadeOut: 0.35)
        let slide = easeInOutCubic((t - 13.4) / 2.3)
        let touchX = lerp(0.20, 0.82, slide)
        let totalSec = 228.0 // 3:48
        let elapsed = lerp(72.0, 138.0, slide) // 1:12 -> 2:18
        let deltaSec = Int(round(elapsed - 72.0))

        drawCenteredText(
            "Alt Kenar  ·  Evrensel Medya Sarma",
            centerX: 960,
            centerY: 912,
            font: makeFont(size: 52, weight: .semibold),
            color: .white,
            kern: -0.8,
            alpha: a
        )
        drawCenteredText(
            "Apple Music  ·  Spotify  ·  VLC  ·  QuickTime  ·  YouTube",
            centerX: 960,
            centerY: 852,
            font: makeFont(size: 23, weight: .regular),
            color: NSColor.white.withAlphaComponent(0.68),
            alpha: a
        )

        let botPad = CGRect(x: 960 - trackpadW / 2, y: 312, width: trackpadW, height: trackpadH)
        drawTrackpad(
            ctx: ctx,
            rect: botPad,
            activeEdge: 4,
            touchNormalized: CGPoint(x: CGFloat(touchX), y: 0.07),
            touchColor: colPurple,
            alpha: a,
            pulsePhase: t * 3.5
        )

        let hudRect = CGRect(x: 960 - 270, y: botPad.minY - 170, width: 540, height: 126)
        drawHorizontalGlassHUD(
            ctx: ctx,
            rect: hudRect,
            accent: colPurple,
            symbol: "forward.fill",
            title: "Medya Sarma",
            valueText: "\(formatMMSS(elapsed)) / \(formatMMSS(totalSec))",
            subtitle: "+\(deltaSec)s  •  Music · Spotify · YouTube",
            value: elapsed / totalSec,
            alpha: a * easeOutCubic((t - 13.1) / 0.35)
        )
    }

    // SCENE 6A (16.4 – 17.7s): All-Edges Harmony + Feature Pills
    if t >= 16.25 && t <= 17.8 {
        let a = windowAlpha(t, start: 16.35, end: 17.75, fadeIn: 0.32, fadeOut: 0.35)
        let padW: CGFloat = 580
        let padH: CGFloat = 364
        let harmonyPad = CGRect(x: 960 - padW / 2, y: 400, width: padW, height: padH)

        drawTrackpad(
            ctx: ctx,
            rect: harmonyPad,
            activeEdge: 5,
            touchNormalized: nil,
            touchColor: nil,
            alpha: a,
            pulsePhase: t * 5.0
        )

        let pills = [
            ("Liquid Glass HUD", colBlue),
            ("12 Dil Desteği", colAmber),
            ("Otomatik Güncelleme", colGreen),
            ("Apple Silicon & Intel", colPurple)
        ]
        let pillW: CGFloat = 278
        let pillH: CGFloat = 54
        let gap: CGFloat = 22
        let totalW = pillW * 4 + gap * 3
        let startX = 960 - totalW / 2
        for (i, pair) in pills.enumerated() {
            let pr = CGRect(x: startX + CGFloat(i) * (pillW + gap), y: 245, width: pillW, height: pillH)
            ctx.saveGState()
            ctx.setAlpha(CGFloat(a))
            fillRoundedRect(ctx: ctx, rect: pr, radius: 27, color: NSColor.white.withAlphaComponent(0.09))
            strokeRoundedRect(ctx: ctx, rect: pr, radius: 27, color: pair.1.withAlphaComponent(0.45), lineWidth: 1.2)
            drawCenteredText(pair.0, centerX: pr.midX, centerY: pr.midY, font: makeFont(size: 19, weight: .medium), color: .white, alpha: 0.94)
            ctx.restoreGState()
        }
    }

    // SCENE 6B (17.55 – 20.5s): Brand Finale — GOZUTOK INSTRUMENTS & SOLUTIONS CO.
    if t >= 17.5 {
        let enter = easeOutCubic((t - 17.55) / 0.55)
        let exitFade = t > 20.0 ? easeOutCubic((20.5 - t) / 0.5) : 1.0
        let a = enter * exitFade

        // Subtle multi-color halo behind brand lockup
        drawRadialGlow(ctx: ctx, center: CGPoint(x: 960, y: 635), radius: 340, color: colBlue, alpha: 0.14 * a)
        drawRadialGlow(ctx: ctx, center: CGPoint(x: 960, y: 420), radius: 380, color: colPurple, alpha: 0.08 * a)

        // Centered app icon
        let iconScale = lerp(0.90, 1.0, springOut((t - 17.55) / 0.8))
        let iconSz = CGFloat(176.0 * iconScale)
        ctx.saveGState()
        ctx.setAlpha(CGFloat(a))
        ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 40, color: NSColor.black.withAlphaComponent(0.6).cgColor)
        ctx.draw(appIconCG, in: CGRect(x: 960 - iconSz / 2, y: 645 - iconSz / 2, width: iconSz, height: iconSz))
        ctx.restoreGState()

        // App name
        drawCenteredText(
            "EdgeTouch",
            centerX: 960,
            centerY: 500,
            font: makeFont(size: 58, weight: .bold),
            color: .white,
            kern: -1.0,
            alpha: a
        )

        // Luminous 4-color accent divider bar
        let barW = CGFloat(520.0 * easeOutCubic((t - 17.72) / 0.55))
        if barW > 4 {
            let divRect = CGRect(x: 960 - barW / 2, y: 444, width: barW, height: 3.5)
            ctx.saveGState()
            ctx.setAlpha(CGFloat(a))
            drawLinearGradientRoundedRect(
                ctx: ctx,
                rect: divRect,
                radius: 2,
                colors: [colBlue, colAmber, colGreen, colPurple],
                start: CGPoint(x: divRect.minX, y: divRect.midY),
                end: CGPoint(x: divRect.maxX, y: divRect.midY)
            )
            ctx.restoreGState()
        }

        // Prominent corporate finale name
        let brandAlpha = easeOutCubic((t - 17.85) / 0.55) * exitFade
        drawCenteredText(
            "GOZUTOK INSTRUMENTS & SOLUTIONS CO.",
            centerX: 960,
            centerY: 382,
            font: makeFont(size: 31, weight: .semibold),
            color: NSColor(srgbRed: 0.94, green: 0.95, blue: 0.98, alpha: 1.0),
            kern: 3.6,
            alpha: brandAlpha
        )
    }

    NSGraphicsContext.restoreGraphicsState()
}

// MARK: - Audio Synthesizer (Ambient Pad + Subtle Glass Chimes)

func generateStereoAudioBuffer(duration: Double, sampleRate: Double) -> CMSampleBuffer? {
    let totalSamples = Int(duration * sampleRate)
    let channels = 2
    let bytesPerSample = MemoryLayout<Float>.size
    let bytesPerFrame = bytesPerSample * channels
    let totalBytes = totalSamples * bytesPerFrame

    var interleaved = [Float](repeating: 0.0, count: totalSamples * channels)

    // Warm chord progression (Hz): Cmaj9, Am9, Fmaj9, G6
    let chords: [[Double]] = [
        [130.81, 196.00, 246.94, 293.66], // Cmaj9
        [110.00, 164.81, 220.00, 246.94], // Am9
        [87.31,  174.61, 220.00, 261.63], // Fmaj7
        [98.00,  196.00, 246.94, 293.66]  // G
    ]
    let chimeTimes: [(Double, Double)] = [
        (0.15, 523.25),   // C5 intro
        (3.50, 659.25),   // E5 Volume
        (6.80, 587.33),   // D5 Brightness
        (10.00, 783.99),  // G5 Keyboard
        (13.00, 659.25),  // E5 Media Scrub
        (16.40, 880.00),  // A5 Harmony
        (17.65, 1046.50)  // C6 Finale GOZUTOK
    ]

    let twoPi = 2.0 * Double.pi
    for i in 0..<totalSamples {
        let t = Double(i) / sampleRate

        // Master envelope (smooth fade in/out)
        let fadeIn = min(1.0, t / 1.1)
        let fadeOut = min(1.0, max(0.0, (duration - t) / 1.2))
        let masterEnv = fadeIn * fadeOut

        // Ambient pad chord selection with smooth crossfade
        let chordLen = 5.125
        let idx = min(chords.count - 1, Int(t / chordLen))
        let localT = t - Double(idx) * chordLen
        let chord = chords[idx]
        var nextChord = chord
        var blend = 0.0
        if idx < chords.count - 1 && localT > chordLen - 1.2 {
            nextChord = chords[idx + 1]
            blend = (localT - (chordLen - 1.2)) / 1.2
        }

        var padL = 0.0
        var padR = 0.0
        for v in 0..<chord.count {
            let f1 = chord[v]
            let f2 = nextChord[v]
            let w1 = (1.0 - blend)
            let w2 = blend
            let shimmer = 1.0 + 0.002 * sin(twoPi * 0.23 * t + Double(v))
            let voiceL = w1 * (0.65 * sin(twoPi * f1 * t) + 0.22 * sin(twoPi * f1 * 2.0 * shimmer * t))
                       + w2 * (0.65 * sin(twoPi * f2 * t) + 0.22 * sin(twoPi * f2 * 2.0 * shimmer * t))
            let voiceR = w1 * (0.65 * sin(twoPi * f1 * 1.0018 * t + 0.4) + 0.22 * sin(twoPi * f1 * 2.002 * t))
                       + w2 * (0.65 * sin(twoPi * f2 * 1.0018 * t + 0.4) + 0.22 * sin(twoPi * f2 * 2.002 * t))
            padL += voiceL * 0.10
            padR += voiceR * 0.10
        }

        // Subtle glass chimes on scene changes
        var chimeL = 0.0
        var chimeR = 0.0
        for (ct, freq) in chimeTimes {
            let dt = t - ct
            if dt >= 0.0 && dt < 2.2 {
                let env = min(1.0, dt / 0.015) * exp(-dt * 2.4)
                let tone = sin(twoPi * freq * dt) + 0.28 * sin(twoPi * freq * 2.0 * dt) * exp(-dt * 3.5)
                let sig = tone * env * 0.10
                chimeL += sig * 0.92
                chimeR += sig * 1.08
            }
        }

        interleaved[i * 2]     = Float((padL + chimeL) * masterEnv)
        interleaved[i * 2 + 1] = Float((padR + chimeR) * masterEnv)
    }

    // Peak normalize softly to 0.42
    var peak: Float = 0.0
    for s in interleaved { peak = max(peak, abs(s)) }
    if peak > 0.001 {
        let gain = 0.42 / peak
        for i in 0..<interleaved.count { interleaved[i] *= gain }
    }

    var asbd = AudioStreamBasicDescription(
        mSampleRate: sampleRate,
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
        mBytesPerPacket: UInt32(bytesPerFrame),
        mFramesPerPacket: 1,
        mBytesPerFrame: UInt32(bytesPerFrame),
        mChannelsPerFrame: UInt32(channels),
        mBitsPerChannel: 32,
        mReserved: 0
    )

    var formatDesc: CMAudioFormatDescription?
    guard CMAudioFormatDescriptionCreate(
        allocator: kCFAllocatorDefault,
        asbd: &asbd,
        layoutSize: 0,
        layout: nil,
        magicCookieSize: 0,
        magicCookie: nil,
        extensions: nil,
        formatDescriptionOut: &formatDesc
    ) == noErr, let formatDesc else {
        return nil
    }

    var blockBuffer: CMBlockBuffer?
    guard CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault,
        memoryBlock: nil,
        blockLength: totalBytes,
        blockAllocator: kCFAllocatorDefault,
        customBlockSource: nil,
        offsetToData: 0,
        dataLength: totalBytes,
        flags: 0,
        blockBufferOut: &blockBuffer
    ) == noErr, let blockBuffer else {
        return nil
    }

    let copyStatus = interleaved.withUnsafeBytes { raw in
        CMBlockBufferReplaceDataBytes(
            with: raw.baseAddress!,
            blockBuffer: blockBuffer,
            offsetIntoDestination: 0,
            dataLength: totalBytes
        )
    }
    guard copyStatus == noErr else { return nil }

    var sampleBuffer: CMSampleBuffer?
    let status = CMAudioSampleBufferCreateWithPacketDescriptions(
        allocator: kCFAllocatorDefault,
        dataBuffer: blockBuffer,
        dataReady: true,
        makeDataReadyCallback: nil,
        refcon: nil,
        formatDescription: formatDesc,
        sampleCount: totalSamples,
        presentationTimeStamp: .zero,
        packetDescriptions: nil,
        sampleBufferOut: &sampleBuffer
    )
    return status == noErr ? sampleBuffer : nil
}

// MARK: - AVAssetWriter Encoding Pipeline

try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try? FileManager.default.removeItem(at: outputURL)

let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

let videoSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 12_000_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoExpectedSourceFrameRateKey: Int(fps)
    ]
]
let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
videoInput.expectsMediaDataInRealTime = false

let pixelAttrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
]
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: pixelAttrs)
writer.add(videoInput)

var stereoLayout = AudioChannelLayout()
stereoLayout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
let audioSettings: [String: Any] = [
    AVFormatIDKey: kAudioFormatMPEG4AAC,
    AVSampleRateKey: sampleRate,
    AVNumberOfChannelsKey: 2,
    AVEncoderBitRateKey: 192_000,
    AVChannelLayoutKey: Data(bytes: &stereoLayout, count: MemoryLayout<AudioChannelLayout>.size)
]
let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
audioInput.expectsMediaDataInRealTime = false
writer.add(audioInput)

guard writer.startWriting() else {
    fputs("Error: AVAssetWriter failed to start: \(String(describing: writer.error))\n", stderr)
    exit(1)
}
writer.startSession(atSourceTime: .zero)

// Write synthesized stereo soundtrack
if let audioSample = generateStereoAudioBuffer(duration: duration, sampleRate: sampleRate) {
    while !audioInput.isReadyForMoreMediaData {
        Thread.sleep(forTimeInterval: 0.005)
    }
    audioInput.append(audioSample)
    audioInput.markAsFinished()
} else {
    fputs("Warning: Failed to synthesize audio buffer; continuing video-only.\n", stderr)
    audioInput.markAsFinished()
}

// Render video frames
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue

print("Rendering \(totalFrames) frames (\(width)x\(height) @ \(fps)fps, \(duration)s)...")
for frameIndex in 0..<totalFrames {
    while !videoInput.isReadyForMoreMediaData {
        Thread.sleep(forTimeInterval: 0.003)
    }

    var pixelBuffer: CVPixelBuffer?
    guard let pool = adaptor.pixelBufferPool,
          CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
          let pb = pixelBuffer else {
        fputs("Error: Failed to allocate pixel buffer at frame \(frameIndex)\n", stderr)
        exit(1)
    }

    CVPixelBufferLockBaseAddress(pb, [])
    if let baseAddr = CVPixelBufferGetBaseAddress(pb) {
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        if let ctx = CGContext(
            data: baseAddr,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) {
            let t = Double(frameIndex) / Double(fps)
            renderFrame(ctx: ctx, t: t)
        }
    }
    CVPixelBufferUnlockBaseAddress(pb, [])

    let pts = CMTime(value: CMTimeValue(frameIndex), timescale: fps)
    if !adaptor.append(pb, withPresentationTime: pts) {
        fputs("Error: Failed to append frame \(frameIndex): \(String(describing: writer.error))\n", stderr)
        exit(1)
    }

    if (frameIndex + 1) % 300 == 0 || frameIndex + 1 == totalFrames {
        print("  Progress: \(frameIndex + 1)/\(totalFrames) frames")
    }
}

videoInput.markAsFinished()

let finishSem = DispatchSemaphore(value: 0)
writer.finishWriting {
    finishSem.signal()
}
finishSem.wait()

if writer.status == .completed {
    print("Done! Promo video saved to: \(outputURL.path)")
} else {
    fputs("Error: finishWriting status=\(writer.status.rawValue) error=\(String(describing: writer.error))\n", stderr)
    exit(1)
}
