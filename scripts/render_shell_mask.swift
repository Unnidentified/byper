//
// render_shell_mask.swift
// Renders the exact NotchedRoundedRect mask from src/app/GlassPopover.swift and
// src/app/PopoverTuning+Outline.swift as an 8-bit grayscale PNG for release
// showcase cutouts.
//

import AppKit
import CoreGraphics
import Foundation

struct Params {
    let canvasW: Int
    let canvasH: Int
    let rect: CGRect
    let scale: CGFloat
    let cornerR: CGFloat
    let topRightR: CGFloat
    let bottomRightR: CGFloat
    let brCircular: Bool
    let notchBaseW: CGFloat
    let notchCaretH: CGFloat
    let notchFillet: CGFloat
    let notchTipR: CGFloat
    let notchCenterX: CGFloat
    let outPath: String
}

func die(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(2)
}

func parseArgs() -> Params {
    let args = CommandLine.arguments
    guard args.count == 18 else {
        die("usage: render_shell_mask.swift canvasW canvasH rectX rectY rectW rectH scale cornerR topRightR bottomRightR brStyle notchBaseW notchCaretH notchFillet notchTipR notchCenterX outPath")
    }
    func cg(_ i: Int, _ name: String) -> CGFloat {
        guard let v = Double(args[i]) else { die("invalid number for \(name): \(args[i])") }
        return CGFloat(v)
    }
    guard let canvasW = Int(args[1]), canvasW > 0,
          let canvasH = Int(args[2]), canvasH > 0 else {
        die("invalid canvas dimensions")
    }
    let brStyle = args[11]
    guard brStyle == "continuous" || brStyle == "circular" else {
        die("invalid brStyle: \(brStyle) (expected continuous or circular)")
    }
    return Params(
        canvasW: canvasW,
        canvasH: canvasH,
        rect: CGRect(x: cg(3, "rectX"), y: cg(4, "rectY"),
                     width: cg(5, "rectW"), height: cg(6, "rectH")),
        scale: cg(7, "scale"),
        cornerR: cg(8, "cornerR"),
        topRightR: cg(9, "topRightR"),
        bottomRightR: cg(10, "bottomRightR"),
        brCircular: brStyle == "circular",
        notchBaseW: cg(12, "notchBaseW"),
        notchCaretH: cg(13, "notchCaretH"),
        notchFillet: cg(14, "notchFillet"),
        notchTipR: cg(15, "notchTipR"),
        notchCenterX: cg(16, "notchCenterX"),
        outPath: args[17]
    )
}

let params = parseArgs()
let s = params.scale
let rect = params.rect
let nh = min(params.notchCaretH * s, rect.height / 2)
let top = rect.minY + nh
let bottom = rect.maxY
let left = rect.minX
let right = rect.maxX
let maxR = min(rect.width, bottom - top) / 2
let r = max(0, min(params.cornerR * s, maxR))
let tr = max(0, min(params.topRightR * s, maxR))
let br = max(0, min(params.bottomRightR * s, maxR))

let halfBase = max(1, min(params.notchBaseW * s / 2, rect.width / 2 - r - 2))
let tipRadius = max(0.5, params.notchTipR * s)
let fillet = max(0.5, params.notchFillet * s)

let minCX = left + r + halfBase + fillet
let maxCX = right - r - halfBase - fillet
let cx = maxCX > minCX ? min(max(params.notchCenterX, minCX), maxCX) : rect.midX

let rise = max(0.001, nh - tipRadius)
let d2 = halfBase * halfBase + rise * rise
let tangent = max(0, d2 - tipRadius * tipRadius).squareRoot()
let ux = max(0.001, min(1, (-tipRadius * rise + halfBase * tangent) / d2))
let uy = max(0.001, min(1, (tipRadius + rise * ux) / halfBase))
let len = (ux * ux + uy * uy).squareRoot()
let fx = ux / len
let fy = uy / len

let sweep = atan2(fy, fx)
let arcK = 4.0 / 3.0 * tan(sweep / 4)

let tipY = rect.minY + tipRadius
let tipLeft = CGPoint(x: cx - tipRadius * fy, y: tipY - tipRadius * fx)
let tipRight = CGPoint(x: cx + tipRadius * fy, y: tipY - tipRadius * fx)
let crown = CGPoint(x: cx, y: rect.minY)

let shoulderRun = fillet * (1 - fx) / fy
let leftShoulder = CGPoint(x: cx - halfBase - shoulderRun, y: top)
let leftJoin = CGPoint(x: leftShoulder.x + fillet * fy, y: top - fillet + fillet * fx)
let rightShoulder = CGPoint(x: cx + halfBase + shoulderRun, y: top)
let rightJoin = CGPoint(x: rightShoulder.x - fillet * fy, y: top - fillet + fillet * fx)

let k: CGFloat = 0.5522847498
let p = CGMutablePath()
p.move(to: CGPoint(x: left + r, y: top))

// Top edge up to notch left shoulder.
p.addLine(to: leftShoulder)
p.addCurve(to: leftJoin,
           control1: CGPoint(x: leftShoulder.x + arcK * fillet, y: top),
           control2: CGPoint(x: leftJoin.x - arcK * fillet * fx, y: leftJoin.y + arcK * fillet * fy))

// Notch flanks and rounded tip.
p.addLine(to: tipLeft)
p.addCurve(to: crown,
           control1: CGPoint(x: tipLeft.x + arcK * tipRadius * fx, y: tipLeft.y - arcK * tipRadius * fy),
           control2: CGPoint(x: crown.x - arcK * tipRadius, y: crown.y))
p.addCurve(to: tipRight,
           control1: CGPoint(x: crown.x + arcK * tipRadius, y: crown.y),
           control2: CGPoint(x: tipRight.x - arcK * tipRadius * fx, y: tipRight.y - arcK * tipRadius * fy))
p.addLine(to: rightJoin)
p.addCurve(to: rightShoulder,
           control1: CGPoint(x: rightJoin.x + arcK * fillet * fx, y: rightJoin.y + arcK * fillet * fy),
           control2: CGPoint(x: rightShoulder.x - arcK * fillet, y: top))

// Top-right corner (continuous Bezier).
let lead = min(tr * 1.5, max(0, (right - rightShoulder.x)))
let diag = tr * 0.25
let ctrl = (lead - 2 * diag) / 2
p.addLine(to: CGPoint(x: right - lead, y: top))
if tr > 0 {
    p.addCurve(to: CGPoint(x: right - diag, y: top + diag),
               control1: CGPoint(x: right - lead + ctrl, y: top),
               control2: CGPoint(x: right - 2 * diag, y: top))
    p.addCurve(to: CGPoint(x: right, y: top + lead),
               control1: CGPoint(x: right, y: top + 2 * diag),
               control2: CGPoint(x: right, y: top + lead - ctrl))
}

// Right edge and bottom-right corner.
if params.brCircular {
    p.addLine(to: CGPoint(x: right, y: bottom - br))
    if br > 0 {
        p.addCurve(to: CGPoint(x: right - br, y: bottom),
                   control1: CGPoint(x: right, y: bottom - br + k * br),
                   control2: CGPoint(x: right - br + k * br, y: bottom))
    }
} else {
    let brLead = min(br * 1.5, (bottom - top) / 2)
    let brDiag = brLead / 6
    let brCtrl = (brLead - 2 * brDiag) / 2
    p.addLine(to: CGPoint(x: right, y: bottom - brLead))
    if br > 0 {
        p.addCurve(to: CGPoint(x: right - brDiag, y: bottom - brDiag),
                   control1: CGPoint(x: right, y: bottom - brLead + brCtrl),
                   control2: CGPoint(x: right, y: bottom - 2 * brDiag))
        p.addCurve(to: CGPoint(x: right - brLead, y: bottom),
                   control1: CGPoint(x: right - 2 * brDiag, y: bottom),
                   control2: CGPoint(x: right - brLead + brCtrl, y: bottom))
    }
}

// Bottom edge and bottom-left circular corner.
p.addLine(to: CGPoint(x: left + r, y: bottom))
if r > 0 {
    p.addCurve(to: CGPoint(x: left, y: bottom - r),
               control1: CGPoint(x: left + r - k * r, y: bottom),
               control2: CGPoint(x: left, y: bottom - r + k * r))
}

// Left edge and top-left circular corner.
p.addLine(to: CGPoint(x: left, y: top + r))
if r > 0 {
    p.addCurve(to: CGPoint(x: left + r, y: top),
               control1: CGPoint(x: left, y: top + r - k * r),
               control2: CGPoint(x: left + r - k * r, y: top))
}
p.closeSubpath()

// Flip CTM so y=0 is the top image row, matching PNG coordinates.
let colorSpace = CGColorSpaceCreateDeviceGray()
guard let ctx = CGContext(
    data: nil,
    width: params.canvasW,
    height: params.canvasH,
    bitsPerComponent: 8,
    bytesPerRow: params.canvasW,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.none.rawValue
) else {
    die("failed to create CGContext")
}
ctx.setFillColor(gray: 0, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: params.canvasW, height: params.canvasH))
ctx.translateBy(x: 0, y: CGFloat(params.canvasH))
ctx.scaleBy(x: 1, y: -1)
ctx.setShouldAntialias(true)
ctx.setAllowsAntialiasing(true)
ctx.addPath(p)
ctx.setFillColor(gray: 1, alpha: 1)
ctx.fillPath()

guard let img = ctx.makeImage(),
      let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else {
    die("failed to encode mask PNG")
}
do {
    try png.write(to: URL(fileURLWithPath: params.outPath))
} catch {
    die("failed to write \(params.outPath): \(error)")
}
