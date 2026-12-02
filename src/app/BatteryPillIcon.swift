//
// BatteryPillIcon.swift
// Native macOS Battery Menu Bar Companion App
//

import AppKit
import CoreText

/// Menu bar battery icon: a continuous-corner pill whose fill tracks the charge
/// level, a detached D-shaped terminal nub, and the level (plus a charging bolt
/// when charging) drawn inside.
///
/// Everything is drawn in a 25.5 x 12 design space (body 23 x 12, 1 pt gap,
/// 1.5 pt nub) that matches the system battery at 12 pt menu bar height, so the
/// two sit at the same size and pixel boundaries in the menu bar.
enum BatteryPillIcon {
    /// What the pill reports. Declaration order is precedence: the first
    /// matching case wins, so charging outranks bypass outranks low power.
    enum State {
        case charging
        case bypass
        case lowPower
        case idle
    }

    private static let designWidth: CGFloat = 25.5
    private static let designHeight: CGFloat = 12.0
    private static let bodyWidth: CGFloat = 23.0
    /// Continuous corner radius of the body in 12 pt design units (7.76 px at
    /// 2x). Matches the system battery's continuous squircle corner curve.
    private static let cornerRadius: CGFloat = 3.88
    /// Track alpha in the light-bar idle pill.
    private static let trackOpacity: CGFloat = 0.425
    /// Track alpha on a dark menu bar (idle and coloured states). Measured off
    /// the system battery at 2x (~116 to 120 on a dark bar), which keeps dark
    /// digits legible across both the coloured fill and the track without
    /// splitting a digit across two inks.
    private static let darkTrackOpacity: CGFloat = 0.50
    private static let lightColouredTrackOpacity: CGFloat = 0.20
    private static let nubOpacity: CGFloat = 0.58

    /// How much of the pill the idle knockout removes. Matches the system
    /// battery's 0.85 punch rather than a full 1.00 cut.
    private static let knockoutAlpha: CGFloat = 0.85

    /// Base font size and tracking for SF Pro Semibold in the 12 pt design
    /// space, matched to the system battery's 15 px glyph height at 2x.
    private static let baseFontSize: CGFloat = 10.4
    private static let baseKern: CGFloat = -0.50
    /// Charging bolt dimensions and gap after the percentage digits, matched to
    /// the system battery's 10 x 16 px bolt and 2 px gap at 2x.
    private static let baseBoltWidth: CGFloat = 5.0
    private static let baseBoltHeight: CGFloat = 8.0
    private static let baseBoltGap: CGFloat = 1.00
    /// Maximum share of the body width that digits (plus bolt when charging)
    /// may occupy before scaling down proportionally (e.g. "100" + bolt).
    private static let maxContentWidthRatio: CGFloat = 0.85

    private static let ink = NSColor.black.withAlphaComponent(0.91)
    private static let darkInkAlpha: CGFloat = 0.946
    private static let paper = NSColor.white.withAlphaComponent(darkInkAlpha)
    private static let chargingGreen = NSColor(srgbRed: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255, alpha: 1)
    private static let bypassCopper = NSColor(srgbRed: 0xDC / 255, green: 0x80 / 255, blue: 0x38 / 255, alpha: 1)
    private static let lowPowerGold = NSColor(srgbRed: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255, alpha: 1)
    private static let lowBatteryRed = NSColor(srgbRed: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255, alpha: 1)

    /// Height 12 matches the system battery pill in the menu bar.
    ///
    /// The menu bar brightness is read from the appearance the drawing handler
    /// runs under, not from a parameter: the bar follows the wallpaper, and
    /// that appearance is the only place the value is exposed. AppKit calls
    /// the handler once per candidate appearance and the last pass is the one
    /// on screen, so the icon always lands on the current bar.
    static func image(level: Int, state: State, height: CGFloat = 12) -> NSImage {
        let clamped = min(100, max(0, level))
        let scale = height / designHeight
        let size = NSSize(width: designWidth * scale, height: height)

        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let isDarkMenuBar = NSAppearance.currentDrawing()
                .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ctx.saveGState()
            ctx.scaleBy(x: rect.width / designWidth, y: rect.height / designHeight)
            ctx.setShouldAntialias(true)
            let pxPerPoint = abs(ctx.ctm.a) * designHeight / height
            draw(clamped, state: state, darkMenuBar: isDarkMenuBar,
                 pxPerPoint: pxPerPoint, in: ctx)
            ctx.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(_ level: Int, state: State, darkMenuBar: Bool,
                             pxPerPoint: CGFloat, in ctx: CGContext) {
        let base = darkMenuBar ? paper : ink

        let fill: NSColor
        let isColoured: Bool
        switch state {
        case .charging:
            fill = chargingGreen
            isColoured = true
        case .bypass:
            fill = bypassCopper
            isColoured = true
        case .lowPower:
            fill = lowPowerGold
            isColoured = true
        case .idle:
            if level <= 20 {
                fill = lowBatteryRed
                isColoured = true
            } else {
                fill = base
                isColoured = false
            }
        }

        let body = CGRect(x: 0, y: 0, width: bodyWidth, height: designHeight)
        let bodyPath = continuousRoundedRect(rect: body, cornerRadius: cornerRadius)

        let pxPerUnit = abs(ctx.ctm.a)
        let chargeWidth = chargeEdgePx(level: level,
                                       bodyWidthPx: bodyWidth * pxPerUnit,
                                       pxPerPoint: pxPerPoint) / pxPerUnit

        // Track and charge share one clip so the fill keeps the rounded left
        // edge at low levels. The track is painted only where the charge is
        // not, avoiding double-alpha compounding in the idle state.
        let trackAlpha = isColoured
            ? (darkMenuBar ? darkTrackOpacity : lightColouredTrackOpacity)
            : (darkMenuBar ? darkTrackOpacity : trackOpacity)
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        if chargeWidth > 0 {
            ctx.setFillColor(fill.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: chargeWidth, height: designHeight))
        }
        ctx.setFillColor(base.withAlphaComponent(trackAlpha).cgColor)
        ctx.fill(CGRect(x: chargeWidth, y: 0,
                        width: bodyWidth - chargeWidth, height: designHeight))
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setFillColor(base.withAlphaComponent(nubOpacity).cgColor)
        ctx.addPath(nubPath())
        ctx.fillPath()
        ctx.restoreGState()

        drawContent(level, showBolt: state == .charging, isColoured: isColoured,
                    in: ctx, body: bodyPath)
    }

    /// Where the charge ends, in device pixels, snapped to the point grid to
    /// match the system battery fill quantization.
    private static func chargeEdgePx(level: Int, bodyWidthPx: CGFloat,
                                     pxPerPoint: CGFloat) -> CGFloat {
        (bodyWidthPx * CGFloat(level) / 100 / pxPerPoint).rounded() * pxPerPoint
    }

    /// Continuous squircle rounded rectangle path matching SwiftUI/UIKit
    /// continuous corners without depending on SwiftUI at render time.
    private static func continuousRoundedRect(rect: CGRect, cornerRadius: CGFloat) -> CGPath {
        let limit = min(rect.width, rect.height) / 2.0
        let cr = min(cornerRadius, limit)
        let a = min(1.52866483 * cr, limit)
        let s = a / 1.52866483
        let c1 = 1.08849323 * s
        let c2 = 0.86840689 * s
        let p1x = 0.66993427 * s
        let p1y = 0.06549600 * s
        let c3x = 0.37282392 * s
        let c3y = 0.16906013 * s

        let x0 = rect.minX, x1 = rect.maxX
        let y0 = rect.minY, y1 = rect.maxY
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x0 + a, y: y0))
        path.addLine(to: CGPoint(x: x1 - a, y: y0))
        path.addCurve(to: CGPoint(x: x1 - p1x, y: y0 + p1y),
                      control1: CGPoint(x: x1 - c1, y: y0),
                      control2: CGPoint(x: x1 - c2, y: y0))
        path.addCurve(to: CGPoint(x: x1 - p1y, y: y0 + p1x),
                      control1: CGPoint(x: x1 - c3x, y: y0 + c3y),
                      control2: CGPoint(x: x1 - c3y, y: y0 + c3x))
        path.addCurve(to: CGPoint(x: x1, y: y0 + a),
                      control1: CGPoint(x: x1, y: y0 + c2),
                      control2: CGPoint(x: x1, y: y0 + c1))
        path.addLine(to: CGPoint(x: x1, y: y1 - a))
        path.addCurve(to: CGPoint(x: x1 - p1y, y: y1 - p1x),
                      control1: CGPoint(x: x1, y: y1 - c1),
                      control2: CGPoint(x: x1, y: y1 - c2))
        path.addCurve(to: CGPoint(x: x1 - p1x, y: y1 - p1y),
                      control1: CGPoint(x: x1 - c3y, y: y1 - c3x),
                      control2: CGPoint(x: x1 - c3x, y: y1 - c3y))
        path.addCurve(to: CGPoint(x: x1 - a, y: y1),
                      control1: CGPoint(x: x1 - c2, y: y1),
                      control2: CGPoint(x: x1 - c1, y: y1))
        path.addLine(to: CGPoint(x: x0 + a, y: y1))
        path.addCurve(to: CGPoint(x: x0 + p1x, y: y1 - p1y),
                      control1: CGPoint(x: x0 + c1, y: y1),
                      control2: CGPoint(x: x0 + c2, y: y1))
        path.addCurve(to: CGPoint(x: x0 + p1y, y: y1 - p1x),
                      control1: CGPoint(x: x0 + c3x, y: y1 - c3y),
                      control2: CGPoint(x: x0 + c3y, y: y1 - c3x))
        path.addCurve(to: CGPoint(x: x0, y: y1 - a),
                      control1: CGPoint(x: x0, y: y1 - c2),
                      control2: CGPoint(x: x0, y: y1 - c1))
        path.addLine(to: CGPoint(x: x0, y: y0 + a))
        path.addCurve(to: CGPoint(x: x0 + p1y, y: y0 + p1x),
                      control1: CGPoint(x: x0, y: y0 + c1),
                      control2: CGPoint(x: x0, y: y0 + c2))
        path.addCurve(to: CGPoint(x: x0 + p1x, y: y0 + p1y),
                      control1: CGPoint(x: x0 + c3y, y: y0 + c3x),
                      control2: CGPoint(x: x0 + c3x, y: y0 + c3y))
        path.addCurve(to: CGPoint(x: x0 + a, y: y0),
                      control1: CGPoint(x: x0 + c2, y: y0),
                      control2: CGPoint(x: x0 + c1, y: y0))
        path.closeSubpath()
        return path
    }

    /// Terminal nub: a D shape, flat on the left, superellipse (exponent 1.64)
    /// on the right, spanning 4 x 1.5 pt after a 1 pt gap.
    private static func nubPath() -> CGPath {
        let left: CGFloat = bodyWidth + 1.0
        let bottom: CGFloat = 4.0
        let top: CGFloat = 8.0
        let width: CGFloat = 1.5
        let shoulder: CGFloat = 0.06
        let exponent: CGFloat = 1.64

        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: bottom))
        let steps = 48
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let d = abs(2 * t - 1)
            let s = CGFloat(pow(max(0, 1 - pow(Double(d), Double(exponent))),
                                1 / Double(exponent)))
            path.addLine(to: CGPoint(x: left + shoulder + (width - shoulder) * s,
                                     y: bottom + t * (top - bottom)))
        }
        path.addLine(to: CGPoint(x: left, y: top))
        path.closeSubpath()
        return path
    }

    /// Charging lightning bolt path matched to SF Symbols bolt.fill proportions
    /// with slightly blunted top/bottom tips so both endpoints stay crisp at 2x.
    private static func boltPath(in rect: CGRect) -> CGPath {
        let pts: [(CGFloat, CGFloat)] = [
            (0.64, 1.00),
            (0.75, 1.00),
            (0.56, 0.58),
            (1.00, 0.58),
            (0.35, 0.00),
            (0.24, 0.00),
            (0.44, 0.42),
            (0.00, 0.42),
        ]
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + pts[0].0 * rect.width,
                              y: rect.minY + pts[0].1 * rect.height))
        for i in 1..<pts.count {
            path.addLine(to: CGPoint(x: rect.minX + pts[i].0 * rect.width,
                                     y: rect.minY + pts[i].1 * rect.height))
        }
        path.closeSubpath()
        return path
    }

    /// Draws the percentage digits (and charging bolt when `showBolt` is true),
    /// centered as a group inside `bodyWidth` and scaled uniformly if needed.
    private static func drawContent(_ level: Int, showBolt: Bool, isColoured: Bool,
                                    in ctx: CGContext, body: CGPath) {
        let text = "\(level)"
        func glyphLine(_ font: NSFont, _ kern: CGFloat, _ color: NSColor) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: color,
                .kern: kern
            ]))
        }

        let probeFont = NSFont.systemFont(ofSize: baseFontSize, weight: .semibold)
        let probeBounds = CTLineGetBoundsWithOptions(
            glyphLine(probeFont, baseKern, .black), .useGlyphPathBounds
        )
        guard probeBounds.width > 0, probeBounds.height > 0 else { return }

        let probeTotalWidth = probeBounds.width + (showBolt ? (baseBoltGap + baseBoltWidth) : 0)
        let maxContentWidth = bodyWidth * maxContentWidthRatio
        let fitScale = probeTotalWidth > maxContentWidth ? (maxContentWidth / probeTotalWidth) : 1.0

        let font = NSFont.systemFont(ofSize: baseFontSize * fitScale, weight: .semibold)
        let kern = baseKern * fitScale
        let boltW = baseBoltWidth * fitScale
        let boltH = baseBoltHeight * fitScale
        let boltGap = baseBoltGap * fitScale

        let glyphColor = isColoured ? ink : NSColor.black.withAlphaComponent(knockoutAlpha)
        let line = glyphLine(font, kern, glyphColor)
        let inkBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let totalWidth = inkBounds.width + (showBolt ? (boltGap + boltW) : 0)
        let startX = (bodyWidth - totalWidth) / 2.0

        // Align cap height vertically in designHeight on the device-pixel grid.
        let scaleY = abs(ctx.ctm.d)
        let baselinePx = ((designHeight - font.capHeight) / 2.0 * scaleY).rounded()

        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.setShouldSmoothFonts(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setShouldSubpixelQuantizeFonts(true)
        ctx.setBlendMode(isColoured ? .normal : .destinationOut)
        ctx.textPosition = CGPoint(x: startX - inkBounds.minX, y: baselinePx / scaleY)
        CTLineDraw(line, ctx)

        if showBolt {
            let boltRect = CGRect(
                x: startX + inkBounds.width + boltGap,
                y: (designHeight - boltH) / 2.0,
                width: boltW,
                height: boltH
            )
            ctx.setFillColor(glyphColor.cgColor)
            ctx.addPath(boltPath(in: boltRect))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }
}
