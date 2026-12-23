import QuartzCore
import SwiftUI

// 右の計器の見た目。左は氷の下の海、右は氷の上の、夜の雪町

/// シリーズ共通の、昼と夜の色
struct Frost {
    var day = false
    private func pick(_ d: (Double, Double, Double), _ n: (Double, Double, Double)) -> Color { let c = day ? d : n; return Color(red: c.0, green: c.1, blue: c.2) }
    var skyTop: Color { pick((1, 1, 1), (0.05, 0.07, 0.13)) }
    var skyBottom: Color { pick((0.86, 0.90, 0.96), (0.14, 0.17, 0.28)) }
    var main: Color { pick((0.17, 0.20, 0.28), (0.90, 0.92, 0.97)) }
    var sub: Color { pick((0.39, 0.45, 0.56), (0.62, 0.67, 0.79)) }
    /// 線や枠、つまみの色
    var snow: Color { pick((0.42, 0.50, 0.65), (0.93, 0.95, 1.0)) }
    var rail: Color { day ? Color(red: 0.42, green: 0.50, blue: 0.65).opacity(0.22) : Color(red: 0.72, green: 0.78, blue: 0.95).opacity(0.17) }
    var lamp: Color { pick((0.98, 0.70, 0.28), (1.0, 0.82, 0.52)) }
    var darkPane: Color { pick((0.97, 0.98, 1.0), (0.12, 0.14, 0.23)) }
    /// 生物の色。白い紙の上では、濃くしないと読めない
    func ink(_ c: Color) -> Color {
        guard day, let n = NSColor(c).usingColorSpace(.sRGB) else { return c }
        func f(_ v: CGFloat) -> Double { max(0, Double(v) * 0.95 - 0.28) }
        return Color(red: f(n.redComponent), green: f(n.greenComponent), blue: f(n.blueComponent))
    }
}
private struct FrostKey: EnvironmentKey { static let defaultValue = Frost() }
extension EnvironmentValues { var frost: Frost { get { self[FrostKey.self] } set { self[FrostKey.self] = newValue } } }

extension Font {
    static func mincho(_ s: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: s) }
}

/// 夜空と雪と町。海のようすが、町にもあらわれる
struct TownSky: View {
    @Environment(\.frost) private var frost
    let store: OceanStore
    @ObservedObject var pulse: Signal
    var body: some View {
        GeometryReader { g in
            // 計器の下の、あいたところに町をおく
            let h = min(250, max(56, g.size.height - 590))
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [frost.skyTop, frost.skyBottom], startPoint: .top, endPoint: .bottom)
                Snowfall(load: store.stirring == .freeze ? 1 : min(0.55, max(0, (5 - store.ocean.water) / 24)), day: frost.day)
                Townscape(lit: store.living.count, day: frost.day).equatable().frame(height: h)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 影絵の町。いまいる種の数だけ、窓に灯りがともる
struct Townscape: View, Equatable {
    let lit: Int, day: Bool
    private var frost: Frost { Frost(day: day) }

    private struct Dice: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    var body: some View {
        Canvas { c, size in
            _ = row(&c, size, seed: 11, low: 0.34, high: 0.80, widths: 34...70, wall: day ? Color(red: 0.80, green: 0.84, blue: 0.90) : Color(red: 0.09, green: 0.11, blue: 0.19), snow: day ? Color(red: 0.95, green: 0.97, blue: 0.99) : Color(red: 0.36, green: 0.41, blue: 0.55), depth: 5)
            var panes = row(&c, size, seed: 45, low: 0.20, high: 0.52, widths: 30...62, wall: day ? Color(red: 0.66, green: 0.71, blue: 0.80) : Color(red: 0.045, green: 0.055, blue: 0.10), snow: day ? .white : Color(red: 0.74, green: 0.79, blue: 0.90), depth: 8)
            // つく順番は、いつも同じ
            var d = Dice(s: 7)
            panes.shuffle(using: &d)
            let on = panes.prefix(lit), off = panes.dropFirst(lit)
            for p in off { c.fill(Path(p), with: .color(frost.darkPane.opacity(day ? 0.75 : 1))) }
            c.drawLayer { l in
                l.addFilter(.blur(radius: 6))
                for p in on { l.fill(Path(p.insetBy(dx: -4, dy: -4)), with: .color(frost.lamp.opacity(0.5))) }
            }
            for p in on { c.fill(Path(p), with: .color(frost.lamp.opacity(0.92))) }
            // 地面の雪
            var g = Path()
            g.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: CGFloat(0), through: size.width + 8, by: 8) { g.addLine(to: CGPoint(x: x, y: size.height - 11 - sin(x / 58) * 3 - sin(x / 21) * 1.2)) }
            g.addLine(to: CGPoint(x: size.width + 8, y: size.height))
            c.fill(g, with: .color(day ? .white : Color(red: 0.74, green: 0.79, blue: 0.90)))
        }
    }

    /// 家を1列ならべる。返すのは窓の場所
    private func row(_ c: inout GraphicsContext, _ size: CGSize, seed: UInt64, low: CGFloat, high: CGFloat, widths: ClosedRange<CGFloat>, wall: Color, snow: Color, depth: CGFloat) -> [CGRect] {
        var d = Dice(s: seed), house = Path(), cap = Path(), panes: [CGRect] = [], x: CGFloat = -14
        while x < size.width + 10 {
            let w = CGFloat.random(in: widths, using: &d), h = size.height * .random(in: low...high, using: &d) * 0.86, top = size.height - h, k = depth * .random(in: 0.7...1, using: &d)
            house.addRect(CGRect(x: x, y: top, width: w, height: h))
            switch Int.random(in: 0..<9, using: &d) {
            case 0...3:   // 三角屋根
                let peak = top - w * 0.36
                house.addLines([CGPoint(x: x - 2, y: top), CGPoint(x: x + w / 2, y: peak), CGPoint(x: x + w + 2, y: top)]); house.closeSubpath()
                cap.move(to: CGPoint(x: x - 4, y: top + 1))
                cap.addLine(to: CGPoint(x: x - 3, y: top - k * 0.7))
                cap.addLine(to: CGPoint(x: x + w / 2 - k * 0.6, y: peak - k * 0.6))
                cap.addQuadCurve(to: CGPoint(x: x + w / 2 + k * 0.6, y: peak - k * 0.6), control: CGPoint(x: x + w / 2, y: peak - k * 1.1))
                cap.addLine(to: CGPoint(x: x + w + 3, y: top - k * 0.7))
                cap.addLine(to: CGPoint(x: x + w + 4, y: top + 1))
                cap.addLine(to: CGPoint(x: x + w / 2, y: peak + 1)); cap.closeSubpath()
            case 4:       // 煙突
                house.addRect(CGRect(x: x + w * 0.62, y: top - 13, width: 8, height: 13))
                flat(&cap, x, top, w, k); flat(&cap, x + w * 0.62, top - 13, 8, k * 0.5)
            case 5:       // アンテナ
                house.addRect(CGRect(x: x + w * 0.4, y: top - 20, width: 1.5, height: 20))
                flat(&cap, x, top, w, k)
            default: flat(&cap, x, top, w, k)
            }
            let cols = max(1, Int((w - 8) / 14)), step = (w - 8) / CGFloat(cols)
            for r in 0..<max(1, Int((h - 24) / 17)) { for i in 0..<cols {
                let p = CGRect(x: x + 4 + (CGFloat(i) + 0.5) * step - 3.5, y: top + 9 + CGFloat(r) * 17, width: 7, height: 9)
                if p.maxY < size.height - 17, p.minX > 4, p.maxX < size.width - 4 { panes.append(p) }
            } }
            x += w + .random(in: -3...5, using: &d)
        }
        c.fill(house, with: .color(wall)); c.fill(cap, with: .color(snow))
        // となりの家に半分かくれる窓は使わない
        return panes.filter { p in !panes.contains { $0 != p && $0.insetBy(dx: -2, dy: -2).intersects(p) } }
    }
    private func flat(_ p: inout Path, _ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ k: CGFloat) {
        let l = x - 1.5, r = x + w + 1.5, q = min(w * 0.3, k * 1.4)
        p.move(to: CGPoint(x: l, y: top + 2))
        p.addQuadCurve(to: CGPoint(x: l + q, y: top - k), control: CGPoint(x: l, y: top - k))
        p.addLine(to: CGPoint(x: r - q, y: top - k))
        p.addQuadCurve(to: CGPoint(x: r, y: top + 2), control: CGPoint(x: r, y: top - k)); p.closeSubpath()
    }
}

/// 降る雪。一粒ずつ Core Animation にまかせるので軽い（ゆきまちモニターと同じ作り）
struct Snowfall: NSViewRepresentable {
    let load: Double, day: Bool
    func makeNSView(context: Context) -> SnowLayerView { SnowLayerView() }
    func updateNSView(_ v: SnowLayerView, context: Context) { v.target = load; v.day = day }
}
final class SnowLayerView: NSView {
    var target = 0.0
    var day = false { didSet { if day != oldValue { for f in flakes { f.layer.backgroundColor = tint } } } }
    private var tint: CGColor { day ? CGColor(srgbRed: 0.62, green: 0.68, blue: 0.78, alpha: 1) : CGColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 1) }
    private var load = 0.0, carry = 0.0, flakes: [(layer: CALayer, end: CFTimeInterval)] = [], timer: Timer?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func tick() {
        let now = CACurrentMediaTime()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        flakes.removeAll { f in if f.end < now { f.layer.removeFromSuperlayer(); return true }; return false }
        guard let window, window.occlusionState.contains(.visible), bounds.width > 0 else { return }
        load += (target - load) * 0.15
        carry += 0.25 * (1.5 + 26 * load)
        while carry >= 1 { carry -= 1; if flakes.count < 350 { drop(now + .random(in: 0...0.25)) } }
    }
    private func drop(_ start: CFTimeInterval) {
        let r = CGFloat.random(in: 1...2.5), top = bounds.height + 6, time = Double((top + 8) / ((24 + r * 14 + .random(in: 0...16)) * (1 + CGFloat(load) * 1.6))), wind = CGFloat(max(0, load - 0.5)) * 340
        let f = CALayer()
        f.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2); f.cornerRadius = r
        f.backgroundColor = tint; f.opacity = .random(in: 0.3...0.7)
        f.position = CGPoint(x: .random(in: 0...(bounds.width + wind)), y: -8)
        let fall = CABasicAnimation(keyPath: "position"), sway = CABasicAnimation(keyPath: "position.x"), w = CGFloat.random(in: 5...14) * (Bool.random() ? 1 : -1)
        fall.fromValue = CGPoint(x: f.position.x, y: top); fall.toValue = CGPoint(x: f.position.x - wind, y: -8); fall.duration = time; fall.beginTime = start; fall.fillMode = .backwards
        sway.isAdditive = true; sway.fromValue = -w; sway.toValue = w; sway.duration = .random(in: 2...4.5); sway.autoreverses = true; sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); sway.timeOffset = .random(in: 0...4)
        f.add(fall, forKey: "fall"); f.add(sway, forKey: "sway")
        layer?.addSublayer(f)
        flakes.append((f, start + time))
    }
}

// MARK: - 部品

/// 細い棒。先に、小さな雪がのる
struct FrostBar: View {
    @Environment(\.frost) private var frost
    let label: String, value: Double, base: Double?, color: Color
    var body: some View {
        HStack(spacing: 9) {
            Text(label).font(.mincho(12)).foregroundStyle(frost.sub).frame(width: 42, alignment: .leading)
            Canvas { c, s in
                let y = s.height / 2, x = 2 + (s.width - 4) * min(1, max(0, value))
                c.fill(Path(roundedRect: CGRect(x: 0, y: y - 1, width: s.width, height: 2), cornerRadius: 1), with: .color(frost.rail))
                c.fill(Path(roundedRect: CGRect(x: 0, y: y - 1.5, width: x, height: 3), cornerRadius: 1.5), with: .color(frost.ink(color).opacity(0.9)))
                if let base { c.fill(Path(CGRect(x: 2 + (s.width - 4) * base - 0.5, y: y - 4, width: 1, height: 8)), with: .color(frost.sub)) }
                c.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(frost.snow))
            }.frame(height: 10)
            Text("\(Int((value * 100).rounded()))").font(.mincho(12)).frame(width: 24, alignment: .trailing)
        }
        .frame(height: 14)
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue("\(Int((value * 100).rounded()))")
    }
}
/// 雪玉をころがす、つまみ
struct SnowSlider: View {
    @Environment(\.frost) private var frost
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        GeometryReader { g in
            let r: CGFloat = 6.5, w = max(1, g.size.width - r * 2), x = w * (value - range.lowerBound) / (range.upperBound - range.lowerBound), y = g.size.height / 2
            ZStack(alignment: .topLeading) {
                Capsule().fill(frost.rail).frame(height: 2).offset(y: y - 1)
                Capsule().fill(frost.snow.opacity(0.55)).frame(width: x + r, height: 2).offset(y: y - 1)
                Circle().fill(RadialGradient(colors: [.white, Color(red: 0.76, green: 0.82, blue: 0.94)], center: UnitPoint(x: 0.36, y: 0.32), startRadius: 0, endRadius: 9))
                    .frame(width: r * 2, height: r * 2).overlay(Circle().stroke(frost.snow.opacity(frost.day ? 0.45 : 0), lineWidth: 0.7)).shadow(color: .black.opacity(frost.day ? 0.22 : 0.35), radius: 2, y: 1).offset(x: x, y: y - r)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in value = range.lowerBound + (range.upperBound - range.lowerBound) * min(1, max(0, (e.location.x - r) / w)) })
        }
        .frame(height: 20)
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(label) } }
    }
}
/// 入れると灯りがともる、小さな窓
struct WindowToggle: ToggleStyle {
    @Environment(\.frost) private var frost
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5).fill(c.isOn ? frost.lamp : frost.darkPane).frame(width: 10, height: 12)
                    .overlay { Path { p in p.move(to: CGPoint(x: 5, y: 0)); p.addLine(to: CGPoint(x: 5, y: 12)); p.move(to: CGPoint(x: 0, y: 6)); p.addLine(to: CGPoint(x: 10, y: 6)) }.stroke((frost.day ? frost.sub : frost.skyTop).opacity(0.7), lineWidth: 1) }
                    .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(frost.sub.opacity(0.7), lineWidth: 1))
                    .shadow(color: c.isOn ? frost.lamp.opacity(0.8) : .clear, radius: 5)
                c.label
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).accessibilityAddTraits(c.isOn ? .isSelected : [])
    }
}
