// 雪の結晶をのぞく顕微鏡のアプリアイコン (1024x1024 PNG) を描く。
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

// 顕微鏡
let pale = rgb(0.62, 0.70, 0.82), axis: CGFloat = 430
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0.25, 0.33, 0.48, 0.25))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.setStrokeColor(blue)
ctx.setLineWidth(46)
// 腕：筒の横から、台までまわる弧
ctx.addArc(center: CGPoint(x: axis + 10, y: 470), radius: 278, startAngle: 1.18, endAngle: -1.18, clockwise: true)
ctx.strokePath()
// 台
ctx.move(to: CGPoint(x: 270, y: 190)); ctx.addLine(to: CGPoint(x: 760, y: 190))
// 接眼レンズ
ctx.move(to: CGPoint(x: axis - 62, y: 868)); ctx.addLine(to: CGPoint(x: axis + 62, y: 868))
ctx.strokePath()
// 対物レンズ
ctx.setFillColor(blue)
ctx.addPath(CGPath(roundedRect: CGRect(x: axis - 42, y: 500, width: 84, height: 90), cornerWidth: 18, cornerHeight: 18, transform: nil))
ctx.fillPath()
// 筒
ctx.setFillColor(rgb(1, 1, 1))
ctx.addPath(CGPath(roundedRect: CGRect(x: axis - 78, y: 580, width: 156, height: 246), cornerWidth: 34, cornerHeight: 34, transform: nil))
ctx.drawPath(using: .fillStroke)
ctx.endTransparencyLayer()
ctx.restoreGState()
// 筒の光と、のせ台
ctx.setStrokeColor(pale)
ctx.setLineWidth(28)
ctx.move(to: CGPoint(x: axis - 26, y: 660)); ctx.addLine(to: CGPoint(x: axis - 26, y: 752))
ctx.move(to: CGPoint(x: axis - 130, y: 262)); ctx.addLine(to: CGPoint(x: axis + 130, y: 262))
ctx.strokePath()

// のぞいているのは、雪の結晶
let core = CGPoint(x: axis, y: 385)
func point(_ d: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: core.x + cos(a) * d, y: core.y + sin(a) * d) }
ctx.setStrokeColor(blue)
let R: CGFloat = 96
ctx.setLineWidth(17)
for i in 0..<6 {
    let a = CGFloat(i) * .pi / 3 + .pi / 2
    ctx.move(to: core)
    ctx.addLine(to: point(R, a))
    for (at, len) in [(0.46, 0.22), (0.76, 0.20)] as [(CGFloat, CGFloat)] {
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
