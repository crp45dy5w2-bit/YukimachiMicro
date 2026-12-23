// 雪の結晶を核に持つ、泳ぐ微生物のアプリアイコン (1024x1024 PNG) を描く。
// 使い方: swift Tools/make_icon.swift <出力先.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
let blue = rgb(0.40, 0.50, 0.66)

// 背景：上は白、下はほんのり青い雪の日の空
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [rgb(1, 1, 1), rgb(0.86, 0.90, 0.96)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: .zero, options: [])

// 小さな雪の粒
var seed: UInt64 = 7
func rnd() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
}
ctx.setFillColor(rgb(0.62, 0.68, 0.78, 0.35))
for _ in 0..<30 {
    let x = rnd() * size, y = rnd() * size, r = 6 + rnd() * 10
    if hypot(x - size / 2, y - size / 2) < 560 { continue }
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

// 右上へ泳ぐ微生物。頭の向きを x 軸にして描く
let tilt: CGFloat = 0.62, c = CGPoint(x: 588, y: 578), pale = rgb(0.62, 0.70, 0.82)
ctx.translateBy(x: c.x, y: c.y)
ctx.rotate(by: tilt)
ctx.scaleBy(x: 0.92, y: 0.92)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let a: CGFloat = 292, b: CGFloat = 206
/// 頭のほうが少し細い、たまご形
func edge(_ t: CGFloat, _ k: CGFloat = 0) -> CGPoint { CGPoint(x: cos(t) * (a + k), y: sin(t) * (b + k) * (1 - 0.13 * cos(t))) }

// せん毛：うしろへ流れる短い毛
ctx.setStrokeColor(pale)
ctx.setLineWidth(24)
for side in [-1.0, 1.0] as [CGFloat] {
    for i in 0..<6 {
        let t = side * (0.50 + CGFloat(i) * 0.36), p = edge(t, 30), q = edge(t, 92)
        ctx.move(to: p)
        ctx.addQuadCurve(to: CGPoint(x: q.x - 34, y: q.y), control: CGPoint(x: (p.x + q.x) / 2 + 6, y: (p.y + q.y) / 2 + side * 8))
    }
}
ctx.strokePath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0.25, 0.33, 0.48, 0.25))
ctx.setStrokeColor(blue)
// べん毛：2本の波
ctx.setLineWidth(34)
for y in [-62.0, 62.0] as [CGFloat] {
    let x0 = -a + 8
    ctx.move(to: CGPoint(x: x0, y: y))
    for i in 1...60 {
        let u = CGFloat(i) / 60
        ctx.addLine(to: CGPoint(x: x0 - u * 285, y: y * (1 + u * 0.55) + sin(u * .pi * 2.6) * 42 * min(1, u * 3)))
    }
}
ctx.strokePath()
// 体
let body = CGMutablePath()
for i in 0..<120 { let p = edge(CGFloat(i) / 120 * .pi * 2); i == 0 ? body.move(to: p) : body.addLine(to: p) }
body.closeSubpath()
ctx.addPath(body)
ctx.setFillColor(rgb(1, 1, 1))
ctx.setLineWidth(46)
ctx.drawPath(using: .fillStroke)
ctx.restoreGState()
// 眼点
ctx.setFillColor(pale)
ctx.fillEllipse(in: CGRect(x: 172, y: 34, width: 54, height: 54))

// 核は、雪の結晶
let core = CGPoint(x: -38, y: 0)
func point(_ d: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: core.x + cos(a) * d, y: core.y + sin(a) * d) }
ctx.setStrokeColor(blue)
let R: CGFloat = 128
ctx.setLineWidth(20)
for i in 0..<6 {
    let a = CGFloat(i) * .pi / 3 + .pi / 2 - tilt
    ctx.move(to: core)
    ctx.addLine(to: point(R, a))
    for (at, len) in [(0.42, 0.20), (0.64, 0.20), (0.84, 0.12)] as [(CGFloat, CGFloat)] {
        let base = point(R * at, a)
        for side in [-1.0, 1.0] as [CGFloat] {
            let ba = a + side * .pi / 3
            ctx.move(to: base)
            ctx.addLine(to: CGPoint(x: base.x + cos(ba) * R * len, y: base.y + sin(ba) * R * len))
        }
    }
}
ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
