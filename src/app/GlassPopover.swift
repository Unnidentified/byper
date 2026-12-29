//
// GlassPopover.swift
// Native macOS Battery Menu Bar Companion App
//
// The popover shell. A native NSPopover owns the menu bar selection pill,
// click tracking, and transient dismissal, while its stock frame view is hidden
// so the custom notched Liquid Glass shell renders cleanly inside it.
//

import AppKit
import QuartzCore
import SwiftUI

// MARK: - Tuning
//
// Every number the shell cares about lives here. Change one, rebuild, done.

enum PopoverTuning {
    // Shell body
    static let contentPadding: CGFloat = 11
    static let railWidth: CGFloat = 26
    static let railGap: CGFloat = 8
    // Derived from the baseline 244 pt shell (11 left, 32 rail, 12 gap, 178 card, 11 right)
    // so changing railWidth or railGap keeps the card 178 pt wide.
    static let shellWidth: CGFloat = 244 - (contentPadding - railGap) - (12 - railGap) - (32 - railWidth)
    // Concentric with the rail's rounded cap: 4 pt from the top and sides.
    static let railKnobSize: CGFloat = railWidth - 8
    // Concentric with the card: cardCornerRadius 15 plus the contentPadding 11
    // gutter the card sits in gives 26. The old 20 was 6 pt tighter than that,
    // so the shell's arc and the card's arc did not share a centre.
    static let cornerRadius: CGFloat = 26

    // Notch (the tab that points at the menu bar icon). Its proportions live in
    // PopoverTuning+Outline.swift, next to the path that draws them.

    // Shell finish. One switch, two presets.
    //   .clear  brown tint 0.20. A touch darker and warmer than bare glass,
    //           still transparent enough to take the wallpaper.
    //   .dark   brown tint 0.45. Keeps the old dark look on light wallpapers.
    // The system setting Appearance > Liquid Glass > Clear / Tinted stacks on
    // top of this, so both presets have to hold up in both modes.
    enum ShellStyle {
        case clear
        case dark
    }

    static let shellStyle: ShellStyle = .clear

    // The tint colour (this is the one knob: change it to retint the glass).
    // Neutral frosted grey tint (#333432) matching pathp's outer shell so dark
    // backdrops read ~#333333 and lighter sky/window backdrops read ~#4D4F4C
    // while keeping Liquid Glass translucency intact.
    static let glassTintColor = Color(red: 0.200, green: 0.204, blue: 0.196)

    // Low-to-mid opacity keeps wallpaper refraction visible without turning
    // opaque or muddy.
    static var glassTintOpacity: Double {
        switch shellStyle {
        case .clear: return 0.48
        case .dark: return 0.62
        }
    }
    static var glassTint: Color { glassTintColor.opacity(glassTintOpacity) }

    // Top bar sits on the glass, so its track needs a floor that survives a
    // bright wallpaper. The hairline separates the track from the glass where
    // the glass is nearly white.
    static var trackOpacity: Double {
        switch shellStyle {
        case .clear: return 0.22
        case .dark: return 0.18
        }
    }
    static let trackHairlineOpacity: Double = 0.15
    static let trackHairlineWidth: CGFloat = 0.5

    // Inner card. Opaque on purpose: it sits on the glass, it is not part of it.
    // The fill is the old popover wash composited flat (0.11/0.10/0.10 base plus
    // the #782800 wash at 10%), so the card looks exactly as it did before.
    static let cardCornerRadius: CGFloat = 15
    static let cardFill = Color(red: 0.146, green: 0.106, blue: 0.090)
    // Space between the card's top edge and its first row. The master rail
    // reads it so the two tops line up.
    static let cardTopPadding: CGFloat = 6

    // Sunken card. Light comes from above, so the shadow sits inside the top
    // edge and the light sits on the bottom lip. No outer drop shadow.
    static let innerShadowOpacity: Double = 0.45
    static let innerShadowRadius: CGFloat = 6
    static let innerShadowOffsetY: CGFloat = 3
    static let rimShadowOpacity: Double = 0.40
    static let rimLightOpacity: Double = 0.30
    // How far in from each side the rim fades out before it reaches the edge.
    static let rimFadeInset: CGFloat = 0.16


    // Fallback shell: macOS before 26, or Reduce Transparency.
    static let solidShell = Color(red: 0.200, green: 0.200, blue: 0.200)


    static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

}

// MARK: - Notched outline
//
// One closed path: rounded body plus the tab rising out of its top edge. The
// notch is spliced into the top edge rather than added as a second subpath, so
// the glass rim runs around the tab without a seam across its base.

struct NotchedRoundedRect: Shape, Animatable {
    var cornerRadius: CGFloat = PopoverTuning.cornerRadius
    // Minimal rounding (1 pt continuous) on the top-right corner.
    var topRightRadius: CGFloat = PopoverTuning.topRightCornerRadius
    // Matches the inner card's bottom-right corner radius.
    var bottomRightRadius: CGFloat = PopoverTuning.bottomRightCornerRadius
    var notchCenterX: CGFloat = PopoverTuning.shellWidth / 2

    var animatableData: CGFloat {
        get { notchCenterX }
        set { notchCenterX = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()

        let nh = min(PopoverTuning.notchCaretHeight, rect.height / 2)
        let top = rect.minY + nh
        let bottom = rect.maxY
        let left = rect.minX
        let right = rect.maxX
        let r = max(0, min(cornerRadius, min(rect.width, bottom - top) / 2))
        let tr = max(0, min(topRightRadius, min(rect.width, bottom - top) / 2))
        let br = max(0, min(bottomRightRadius, min(rect.width, bottom - top) / 2))

        // Notch proportions. The base is where the flank lines meet the top
        // edge; the shoulder fillets start a little further out, so the flat
        // part of the top edge is a touch wider than the base.
        let halfBase = max(1, min(PopoverTuning.notchBaseWidth / 2, rect.width / 2 - r - 2))
        let tipRadius = max(0.5, PopoverTuning.notchTipRadius)
        let fillet = max(0.5, PopoverTuning.notchShoulderFillet)

        // Keep the tab clear of the body's corner arcs: the shoulder starts at
        // the point where the top edge stops being an arc.
        let minCX = left + r + halfBase + fillet
        let maxCX = right - r - halfBase - fillet
        let cx = maxCX > minCX ? min(max(notchCenterX, minCX), maxCX) : rect.midX

        // Flank direction. The flank leaves the base corner and runs tangent to
        // the tip circle, whose centre sits one tip radius below the top of the
        // rect so the arc's crown lands exactly on rect.minY. Solving for the
        // tangent gives the direction, so the apex angle falls out of the base,
        // the height and the tip radius instead of being set directly.
        let rise = max(0.001, nh - tipRadius)
        let d2 = halfBase * halfBase + rise * rise
        let tangent = max(0, d2 - tipRadius * tipRadius).squareRoot()
        let ux = max(0.001, min(1, (-tipRadius * rise + halfBase * tangent) / d2))
        let uy = max(0.001, min(1, (tipRadius + rise * ux) / halfBase))
        let len = (ux * ux + uy * uy).squareRoot()
        let fx = ux / len
        let fy = uy / len

        // Both arcs sweep the angle between the top edge and the flank, so one
        // control offset serves the tip and the shoulders.
        let sweep = atan2(fy, fx)
        let arcK = 4.0 / 3.0 * tan(sweep / 4)

        // Tip arc: centre one tip radius below the crown, tangent points where
        // the flanks touch it.
        let tipY = rect.minY + tipRadius
        let tipLeft = CGPoint(x: cx - tipRadius * fy, y: tipY - tipRadius * fx)
        let tipRight = CGPoint(x: cx + tipRadius * fy, y: tipY - tipRadius * fx)
        let crown = CGPoint(x: cx, y: rect.minY)

        // Shoulder fillets: circles of radius fillet tangent to the top edge and
        // to the flank, so the shoulder leaves the top edge horizontally and
        // joins the flank along its own direction.
        let shoulderRun = fillet * (1 - fx) / fy
        let leftShoulder = CGPoint(x: cx - halfBase - shoulderRun, y: top)
        let leftJoin = CGPoint(x: leftShoulder.x + fillet * fy,
                               y: top - fillet + fillet * fx)
        let rightShoulder = CGPoint(x: cx + halfBase + shoulderRun, y: top)
        let rightJoin = CGPoint(x: rightShoulder.x - fillet * fy,
                                y: top - fillet + fillet * fx)

        // Top-right corner: continuous, so it starts 1.5 radii before the corner
        // and leaves the top edge with zero curvature instead of a circular
        // arc's sudden bend. Two cubics meet on the diagonal, where the
        // curvature is highest.
        let lead = tr * 1.5
        let diag = tr * 0.25
        let ctrl = (lead - 2 * diag) / 2

        // Circle-to-Bezier constant, so the corners stay circular without
        // depending on arc winding in a flipped coordinate space.
        let k: CGFloat = 0.5522847498

        p.move(to: CGPoint(x: left + r, y: top))

        // Top edge, up to the notch's left shoulder.
        p.addLine(to: leftShoulder)
        p.addCurve(to: leftJoin,
                   control1: CGPoint(x: leftShoulder.x + arcK * fillet, y: top),
                   control2: CGPoint(x: leftJoin.x - arcK * fillet * fx,
                                     y: leftJoin.y + arcK * fillet * fy))

        // Left flank, rounded tip, right flank.
        p.addLine(to: tipLeft)
        p.addCurve(to: crown,
                   control1: CGPoint(x: tipLeft.x + arcK * tipRadius * fx,
                                     y: tipLeft.y - arcK * tipRadius * fy),
                   control2: CGPoint(x: crown.x - arcK * tipRadius, y: crown.y))
        p.addCurve(to: tipRight,
                   control1: CGPoint(x: crown.x + arcK * tipRadius, y: crown.y),
                   control2: CGPoint(x: tipRight.x - arcK * tipRadius * fx,
                                     y: tipRight.y - arcK * tipRadius * fy))
        p.addLine(to: rightJoin)
        p.addCurve(to: rightShoulder,
                   control1: CGPoint(x: rightJoin.x + arcK * fillet * fx,
                                     y: rightJoin.y + arcK * fillet * fy),
                   control2: CGPoint(x: rightShoulder.x - arcK * fillet, y: top))

        // Top edge, on to the top-right corner.
        p.addLine(to: CGPoint(x: right - lead, y: top))
        if tr > 0 {
            p.addCurve(to: CGPoint(x: right - diag, y: top + diag),
                       control1: CGPoint(x: right - lead + ctrl, y: top),
                       control2: CGPoint(x: right - 2 * diag, y: top))
            p.addCurve(to: CGPoint(x: right, y: top + lead),
                       control1: CGPoint(x: right, y: top + 2 * diag),
                       control2: CGPoint(x: right, y: top + lead - ctrl))
        }

        // Right side, bottom-right corner (continuous curve matching the inner
        // card's bottom-right corner).
        let brLead = min(br * 1.5, (bottom - top) / 2)
        let brDiag = brLead / 6
        let brCtrl = (brLead - 2 * brDiag) / 2
        p.addLine(to: CGPoint(x: right, y: bottom - brLead))
        p.addCurve(to: CGPoint(x: right - brDiag, y: bottom - brDiag),
                   control1: CGPoint(x: right, y: bottom - brLead + brCtrl),
                   control2: CGPoint(x: right, y: bottom - 2 * brDiag))
        p.addCurve(to: CGPoint(x: right - brLead, y: bottom),
                   control1: CGPoint(x: right - 2 * brDiag, y: bottom),
                   control2: CGPoint(x: right - brLead + brCtrl, y: bottom))

        // Bottom edge, bottom-left corner.
        p.addLine(to: CGPoint(x: left + r, y: bottom))
        p.addCurve(to: CGPoint(x: left, y: bottom - r),
                   control1: CGPoint(x: left + r - k * r, y: bottom),
                   control2: CGPoint(x: left, y: bottom - r + k * r))

        // Left side, top-left corner.
        p.addLine(to: CGPoint(x: left, y: top + r))
        p.addCurve(to: CGPoint(x: left + r, y: top),
                   control1: CGPoint(x: left, y: top + r - k * r),
                   control2: CGPoint(x: left + r - k * r, y: top))

        p.closeSubpath()
        return p
    }
}

// MARK: - Shell

struct GlassShell<Content: View>: View {
    var notchCenterX: CGFloat
    var content: Content

    init(notchCenterX: CGFloat, @ViewBuilder content: () -> Content) {
        self.notchCenterX = notchCenterX
        self.content = content()
    }

    private var shape: NotchedRoundedRect {
        NotchedRoundedRect(
            cornerRadius: PopoverTuning.cornerRadius,
            notchCenterX: notchCenterX
        )
    }

    var body: some View {
        content
            // The body's top edge sits the caret's height below the panel
            // top, so the content starts there. It used to read notchHeight,
            // which stopped matching the path once the caret grew.
            .padding(.top, PopoverTuning.notchCaretHeight)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: PopoverTuning.shellWidth)
            // Keep the greedy Color.clear glass background inside .background
            // so it always hugs content instead of inflating the popover window.
            .background(shell)
            // The panel is non-opaque, so the whole notched outline has to be a
            // hit target. Without this, clicks on the glass between controls
            // fall through to whatever is behind the window.
            .contentShape(shape)
    }

    @ViewBuilder
    private var shell: some View {
        if #available(macOS 26.0, *), !PopoverTuning.reduceTransparency {
            Color.clear
                .glassEffect(.regular.tint(PopoverTuning.glassTint), in: shape)
                .clipShape(shape)
        } else {
            shape.fill(PopoverTuning.solidShell)
        }
    }
}

// MARK: - Anchor

/// Where the notch points, in the shell's own coordinate space. The panel
/// updates it on every show so the arrow tracks the status item even when the
/// panel itself had to be clamped to the screen edge.
final class PopoverAnchor: ObservableObject {
    @Published var notchCenterX: CGFloat = PopoverTuning.shellWidth / 2
    var onSizeChange: ((CGSize) -> Void)?
}

private struct PopoverSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 { value = next }
    }
}

// Extra transparent gutter inside NSPopover so macOS 26's _NSPopoverWindow
// corner clip never shaves off the minimal 1 pt outer top-right corner.
private let popoverGutterX: CGFloat = 18
private let popoverGutterTop: CGFloat = 6

struct PopoverRoot<Content: View>: View {
    @ObservedObject var anchor: PopoverAnchor
    var content: Content

    var body: some View {
        GlassShell(notchCenterX: anchor.notchCenterX) {
            content
        }
        .padding(.horizontal, popoverGutterX)
        .padding(.top, popoverGutterTop)
        .background(
            GeometryReader { g in
                Color.clear.preference(key: PopoverSizeKey.self, value: g.size)
            }
        )
        .onPreferenceChange(PopoverSizeKey.self) { anchor.onSizeChange?($0) }
        .ignoresSafeArea()
    }
}

// MARK: - Sunken card
//
// The card sits in the glass rather than on it: shadow inside the top edge,
// light on the bottom lip, nothing on the outside. Kept as its own modifier so
// the view that uses it stays inside the type checker's budget.

/// Per-corner continuous rounded rectangle for macOS 11+ (UnevenRoundedRectangle
/// requires macOS 14). Uses the same 1.5-radius continuous cubic profile as
/// NotchedRoundedRect so the inner card's top-right corner matches the shell's.
struct CardRoundedRect: InsettableShape {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomRight: CGFloat
    var bottomLeft: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> CardRoundedRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard box.width > 0, box.height > 0 else { return Path() }

        let limit = min(box.width, box.height) / 2
        func clampLead(_ raw: CGFloat) -> CGFloat {
            let r = max(0, raw - insetAmount)
            return min(r * 1.5, limit)
        }

        let tl = clampLead(topLeft)
        let tr = clampLead(topRight)
        let br = clampLead(bottomRight)
        let bl = clampLead(bottomLeft)

        let left = box.minX
        let right = box.maxX
        let top = box.minY
        let bottom = box.maxY

        var p = Path()
        p.move(to: CGPoint(x: left + tl, y: top))

        // Top edge -> top-right corner
        p.addLine(to: CGPoint(x: right - tr, y: top))
        if tr > 0 {
            let d = tr / 6
            let c = (tr - 2 * d) / 2
            p.addCurve(to: CGPoint(x: right - d, y: top + d),
                       control1: CGPoint(x: right - tr + c, y: top),
                       control2: CGPoint(x: right - 2 * d, y: top))
            p.addCurve(to: CGPoint(x: right, y: top + tr),
                       control1: CGPoint(x: right, y: top + 2 * d),
                       control2: CGPoint(x: right, y: top + tr - c))
        }

        // Right edge -> bottom-right corner
        p.addLine(to: CGPoint(x: right, y: bottom - br))
        if br > 0 {
            let d = br / 6
            let c = (br - 2 * d) / 2
            p.addCurve(to: CGPoint(x: right - d, y: bottom - d),
                       control1: CGPoint(x: right, y: bottom - br + c),
                       control2: CGPoint(x: right, y: bottom - 2 * d))
            p.addCurve(to: CGPoint(x: right - br, y: bottom),
                       control1: CGPoint(x: right - 2 * d, y: bottom),
                       control2: CGPoint(x: right - br + c, y: bottom))
        }

        // Bottom edge -> bottom-left corner
        p.addLine(to: CGPoint(x: left + bl, y: bottom))
        if bl > 0 {
            let d = bl / 6
            let c = (bl - 2 * d) / 2
            p.addCurve(to: CGPoint(x: left + d, y: bottom - d),
                       control1: CGPoint(x: left + bl - c, y: bottom),
                       control2: CGPoint(x: left + 2 * d, y: bottom))
            p.addCurve(to: CGPoint(x: left, y: bottom - bl),
                       control1: CGPoint(x: left, y: bottom - 2 * d),
                       control2: CGPoint(x: left, y: bottom - bl + c))
        }

        // Left edge -> top-left corner
        p.addLine(to: CGPoint(x: left, y: top + tl))
        if tl > 0 {
            let d = tl / 6
            let c = (tl - 2 * d) / 2
            p.addCurve(to: CGPoint(x: left + d, y: top + d),
                       control1: CGPoint(x: left, y: top + tl - c),
                       control2: CGPoint(x: left, y: top + 2 * d))
            p.addCurve(to: CGPoint(x: left + tl, y: top),
                       control1: CGPoint(x: left + 2 * d, y: top),
                       control2: CGPoint(x: left + tl - c, y: top))
        }

        p.closeSubpath()
        return p
    }
}

struct SunkenCard: ViewModifier {
    private var shape: CardRoundedRect {
        CardRoundedRect(
            topLeft: PopoverTuning.cardCornerRadius,
            topRight: PopoverTuning.topRightCornerRadius,
            bottomRight: PopoverTuning.cardCornerRadius,
            bottomLeft: PopoverTuning.cardCornerRadius
        )
    }

    /// Inner shadow without `.shadow(.inner:)`, which needs macOS 13 and this
    /// app still targets 11.
    ///
    /// A ring between the card's own outline and the card inset by the blur
    /// radius, blurred in place. The old version stroked a shape expanded past
    /// the edge and pushed it down, which moved the arc's centre and left a
    /// second rounded rectangle visible at the top corners. This one uses the
    /// card's arc, so the shadow and the rim line up exactly. The blur is at
    /// least the ring's width, so the ring's inner boundary has no hard edge.
    private var innerShadow: some View {
        GeometryReader { g in
            let rect = CGRect(origin: .zero, size: g.size)
            let r = PopoverTuning.innerShadowRadius
            let outer = shape.path(in: rect)
            let inner = shape.inset(by: r).path(in: rect)
            var ring = Path()
            ring.addPath(outer)
            ring.addPath(inner)
            return ring
                .fill(shadowGradient, style: FillStyle(eoFill: true))
                .blur(radius: r * PopoverTuning.innerShadowBlurScale)
                .mask(shape.fill(Color.black))
        }
    }

    /// Light comes from above, so the shadow is strongest along the top edge and
    /// gone by the bottom. The slight lean toward the leading edge keeps the
    /// left side a touch darker than the right.
    private var shadowGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(PopoverTuning.innerShadowOpacity), location: 0),
                .init(color: .black.opacity(PopoverTuning.innerShadowOpacity * 0.30), location: 0.45),
                .init(color: .clear, location: 0.85)
            ],
            startPoint: .topLeading,
            endPoint: .bottom
        )
    }

    /// The wash is a fill of the card's own shape, so it has no edge. It sits
    /// under the shadow rather than over it, which keeps the shadow's strength.
    private var background: some View {
        ZStack {
            shape.fill(PopoverTuning.cardFill)
            shape.fill(PopoverTuning.cardWash)
            innerShadow
        }
    }

    private var rimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(PopoverTuning.rimShadowOpacity), location: 0),
                .init(color: .clear, location: 0.5),
                .init(color: .white.opacity(PopoverTuning.rimLightOpacity), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Both ends of the rim fade out, so the hairline never stops dead at the
    /// card's left and right edges.
    private var rimFade: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .white, location: PopoverTuning.rimFadeInset),
                .init(color: .white, location: 1 - PopoverTuning.rimFadeInset),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    /// One hairline hugging the card's edge: dark at the top, light at the
    /// bottom, fading out at both ends.
    ///
    /// It sits just inside the edge rather than just outside. A stroke on a
    /// shape inset outward paints past the view's bounds, and `.mask` clips to
    /// the bounds, which erased it. Inset by 1 the stroke lands inside, the mask
    /// works, and the arc keeps the card's centre so it stays concentric with
    /// the inner shadow.
    private var rim: some View {
        shape
            .inset(by: 1)
            .stroke(rimGradient, lineWidth: 1)
            .mask(rimFade)
    }

    func body(content: Content) -> some View {
        content
            .background(background)
            .overlay(rim)
    }
}

extension View {
    func sunkenCard() -> some View { modifier(SunkenCard()) }
}

// MARK: - Controller

final class PopoverController: NSObject, NSPopoverDelegate {
    let popover = NSPopover()
    let anchor: PopoverAnchor

    private let hosting: NSHostingController<PopoverRoot<AnyView>>
    private weak var anchorButton: NSStatusBarButton?
    private var lastContentHeight: CGFloat?
    private var lastClosedByStatusItemAt: CFAbsoluteTime = 0
    private var lastClosedEventTimestamp: TimeInterval?
    private var frameOverhangMonitor: Any?
    private var escapeKeyMonitor: Any?
    private var isFadingOut = false
    private var isFinishingFadeClose = false
    private var fadeGeneration: UInt64 = 0

    private var fadeOutDuration: TimeInterval {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14
    }

    var onShow: (() -> Void)?
    var onClose: (() -> Void)?

    init<Content: View>(@ViewBuilder content: () -> Content) {
        let anchor = PopoverAnchor()
        self.anchor = anchor
        self.hosting = NSHostingController(
            rootView: PopoverRoot(anchor: anchor, content: AnyView(content()))
        )
        super.init()

        anchor.onSizeChange = { [weak self] size in self?.contentSizeChanged(size) }

        if #available(macOS 13.0, *) {
            // Keep AppKit from asynchronously resizing the popover with
            // unrounded preferred sizes (which drops the window 7 pt back to
            // NSPopoverFrame's default origin and causes a vertical bounce).
            // All sizing flows through contentSizeChanged -> applySize.
            hosting.sizingOptions = []
        }

        popover.behavior = .transient
        popover.animates = false
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: PopoverTuning.shellWidth + popoverGutterX * 2,
                                       height: 238 + popoverGutterTop)
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown && !isFadingOut {
            close()
            return
        }
        // AppKit's .transient monitor dismisses the popover on leftMouseDown
        // before the status button's action fires for that same click. Swallow
        // that trailing toggle so clicking anywhere on the pill closes cleanly
        // without flickering shut and reopening.
        if let ts = lastClosedEventTimestamp,
           let curTs = NSApp.currentEvent?.timestamp,
           abs(curTs - ts) < 0.0001 {
            lastClosedEventTimestamp = nil
            lastClosedByStatusItemAt = 0
            return
        }
        if CFAbsoluteTimeGetCurrent() - lastClosedByStatusItemAt < 0.20 {
            lastClosedEventTimestamp = nil
            lastClosedByStatusItemAt = 0
            return
        }
        lastClosedEventTimestamp = nil
        lastClosedByStatusItemAt = 0
        show(relativeTo: button)
    }

    func show(relativeTo button: NSStatusBarButton) {
        fadeGeneration &+= 1
        let wasFading = isFadingOut
        isFadingOut = false
        isFinishingFadeClose = false
        lastClosedByStatusItemAt = 0
        lastClosedEventTimestamp = nil
        anchorButton = button
        if let popWindow = popover.contentViewController?.view.window {
            withNoAnimation {
                popWindow.alphaValue = 1
                popWindow.ignoresMouseEvents = false
            }
        }
        if wasFading && popover.isShown {
            withNoAnimation { applyChromeAndAlignment(relativeTo: button) }
            if !NSApp.isActive || NSApp.keyWindow == nil {
                popover.contentViewController?.view.window?.makeKey()
            }
            onShow?()
            return
        }
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        let shellW = PopoverTuning.shellWidth + popoverGutterX * 2
        let initialHeight = lastContentHeight ?? (fitting.height > 1 ? ceil(fitting.height) : 238 + popoverGutterTop)
        let target = NSSize(width: shellW, height: initialHeight)
        withNoAnimation {
            popover.contentSize = target
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            applyChromeAndAlignment(relativeTo: button)
        }
        // Only claim key status when our app is not already showing another key
        // window (such as pathp's adbpull/adbpush/Config window). Avoiding
        // makeKey() keeps open window traffic lights and default buttons active
        // while switching between menu bar popovers.
        if !NSApp.isActive || NSApp.keyWindow == nil {
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func close(immediate: Bool = false) {
        guard popover.isShown else { return }
        if immediate || fadeOutDuration == 0 {
            fadeGeneration &+= 1
            isFadingOut = false
            isFinishingFadeClose = true
            if let popWindow = popover.contentViewController?.view.window {
                popWindow.alphaValue = 1
                popWindow.ignoresMouseEvents = false
            }
            popover.performClose(nil)
            isFinishingFadeClose = false
            return
        }
        beginFadeOutClose()
    }

    private func beginFadeOutClose() {
        guard popover.isShown, !isFadingOut else { return }
        guard let popWindow = popover.contentViewController?.view.window else {
            isFinishingFadeClose = true
            popover.performClose(nil)
            isFinishingFadeClose = false
            return
        }
        isFadingOut = true
        fadeGeneration &+= 1
        let gen = fadeGeneration
        let duration = fadeOutDuration
        popWindow.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            popWindow.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            DispatchQueue.main.async {
                guard let self = self, self.fadeGeneration == gen else { return }
                self.isFadingOut = false
                self.isFinishingFadeClose = true
                if self.popover.isShown {
                    self.popover.performClose(nil)
                }
                self.isFinishingFadeClose = false
            }
        })
    }

    private func contentSizeChanged(_ size: CGSize) {
        guard size.height > 1 else { return }
        let h = ceil(size.height)
        lastContentHeight = h
        guard popover.isShown else { return }
        applySize(CGSize(width: PopoverTuning.shellWidth + popoverGutterX * 2, height: h), relativeTo: anchorButton)
    }

    private func applySize(_ rawSize: CGSize, relativeTo button: NSStatusBarButton?) {
        let target = NSSize(
            width: PopoverTuning.shellWidth + popoverGutterX * 2,
            height: ceil(rawSize.height)
        )
        let needsResize = abs(target.width - popover.contentSize.width) > 0.5 ||
                          abs(target.height - popover.contentSize.height) > 0.5
        guard needsResize else {
            if let button = button {
                withNoAnimation { applyChromeAndAlignment(relativeTo: button) }
            }
            return
        }
        withNoAnimation {
            // Update contentSize and re-pin the top edge inside one disabled
            // transaction so WindowServer never composites NSPopoverFrame's
            // intermediate unaligned frame.
            popover.contentSize = target
            if let popWindow = popover.contentViewController?.view.window {
                popWindow.contentView?.superview?.layoutSubtreeIfNeeded()
                popWindow.layoutIfNeeded()
            }
            if let button = button {
                applyChromeAndAlignment(relativeTo: button)
            }
        }
    }

    private func withNoAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        body()
        NSAnimationContext.endGrouping()
        CATransaction.commit()
    }

    private func applyChromeAndAlignment(relativeTo button: NSStatusBarButton) {
        guard let popWindow = popover.contentViewController?.view.window else { return }
        popWindow.hasShadow = false
        popWindow.isOpaque = false
        popWindow.backgroundColor = .clear
        guard let contentView = popWindow.contentView else { return }

        // Hide NSPopoverFrame's stock NSGlassView backdrop, border, and arrow
        // so only our notched Liquid Glass shell draws.
        if let frameView = contentView.superview {
            for sibling in frameView.subviews where sibling !== contentView {
                sibling.isHidden = true
            }
        }

        // Pin the custom notch tip flush with the menu bar bottom edge instead
        // of leaving NSPopoverFrame's internal top padding gap. Use the target
        // contentSize height rather than a possibly stale contentView.bounds
        // immediately after setting popover.contentSize.
        guard let buttonWindow = button.window else { return }
        let frame = popWindow.frame
        let contentH = popover.contentSize.height > 1 ? popover.contentSize.height : contentView.bounds.height
        let contentW = popover.contentSize.width > 1 ? popover.contentSize.width : contentView.bounds.width
        let topInset = max(0, (frame.height - contentH) / 2)
        let leftInset = max(0, (frame.width - contentW) / 2)
        let shellLeftInset = leftInset + popoverGutterX
        let shellTopInset = topInset + popoverGutterTop

        let buttonScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var desiredX = round(buttonScreen.midX - frame.width / 2)
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let vis = screen.visibleFrame
            let margin: CGFloat = 8
            let minX = vis.minX + margin - shellLeftInset
            let maxX = vis.maxX - margin - frame.width + shellLeftInset
            if maxX >= minX {
                desiredX = min(max(desiredX, minX), maxX)
            }
        }
        let desiredY = round(buttonWindow.frame.minY + shellTopInset - frame.height)
        if abs(frame.minX - desiredX) > 0.5 || abs(frame.minY - desiredY) > 0.5 {
            popWindow.setFrameOrigin(NSPoint(x: desiredX, y: desiredY))
        }

        let shellMinX = desiredX + shellLeftInset
        let notchX = buttonScreen.midX - shellMinX
        if abs(anchor.notchCenterX - notchX) > 0.5 {
            anchor.notchCenterX = notchX
        }
    }

    // MARK: NSPopoverDelegate

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        if isFinishingFadeClose {
            return true
        }
        if let buttonWindow = anchorButton?.window {
            // Cover the native 46 pt selection pill overhang around the 42 pt status window.
            let hitRect = buttonWindow.frame.insetBy(dx: -4, dy: -2)
            if hitRect.contains(NSEvent.mouseLocation) {
                lastClosedByStatusItemAt = CFAbsoluteTimeGetCurrent()
                lastClosedEventTimestamp = NSApp.currentEvent?.timestamp
            }
        }
        if isFadingOut {
            return false
        }
        if fadeOutDuration > 0 {
            beginFadeOutClose()
            return false
        }
        return true
    }

    func popoverWillShow(_ notification: Notification) {
        if let button = anchorButton {
            applyChromeAndAlignment(relativeTo: button)
        }
        installOverhangMonitor()
        installEscapeKeyMonitor()
        onShow?()
    }

    func popoverDidShow(_ notification: Notification) {
        if let button = anchorButton {
            applyChromeAndAlignment(relativeTo: button)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        fadeGeneration &+= 1
        isFadingOut = false
        isFinishingFadeClose = false
        if let popWindow = popover.contentViewController?.view.window {
            popWindow.alphaValue = 1
            popWindow.ignoresMouseEvents = false
        }
        removeOverhangMonitor()
        removeEscapeKeyMonitor()
        onClose?()
    }

    /// NSPopoverFrame pads its content view by 13 pt on every side, so the top
    /// of the popover window overlaps the bottom 13 pt of the menu bar strip.
    /// Dismiss immediately when a click lands in that invisible frame margin.
    private func installOverhangMonitor() {
        removeOverhangMonitor()
        frameOverhangMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self = self,
                  self.popover.isShown,
                  let popWindow = self.popover.contentViewController?.view.window,
                  event.window === popWindow,
                  let contentView = popWindow.contentView else {
                return event
            }
            let loc = NSEvent.mouseLocation
            let contentScreen = popWindow.convertToScreen(contentView.convert(contentView.bounds, to: nil))
            let shellScreen = NSRect(
                x: contentScreen.minX + popoverGutterX,
                y: contentScreen.minY,
                width: max(0, contentScreen.width - popoverGutterX * 2),
                height: max(0, contentScreen.height - popoverGutterTop)
            )
            guard !shellScreen.contains(loc) else { return event }
            if let buttonWindow = self.anchorButton?.window,
               buttonWindow.frame.insetBy(dx: -4, dy: -2).contains(loc) {
                self.lastClosedByStatusItemAt = CFAbsoluteTimeGetCurrent()
                self.lastClosedEventTimestamp = event.timestamp
            }
            self.close()
            return nil
        }
    }

    private func removeOverhangMonitor() {
        if let monitor = frameOverhangMonitor {
            NSEvent.removeMonitor(monitor)
            frameOverhangMonitor = nil
        }
    }

    // Handle Escape when the popover stayed non-key to avoid dimming an open
    // window in the same app.
    private func installEscapeKeyMonitor() {
        removeEscapeKeyMonitor()
        escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self,
                  self.popover.isShown,
                  event.keyCode == 53 else {
                return event
            }
            if let popWindow = self.popover.contentViewController?.view.window,
               NSApp.keyWindow === popWindow {
                return event
            }
            self.close()
            return nil
        }
    }

    private func removeEscapeKeyMonitor() {
        if let monitor = escapeKeyMonitor {
            NSEvent.removeMonitor(monitor)
            escapeKeyMonitor = nil
        }
    }
}
