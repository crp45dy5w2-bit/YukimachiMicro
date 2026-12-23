import SwiftUI

@main
struct YukimachiMicroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    var body: some Scene {
        Window("Yukimachi micro.", id: "main") {
            MicroScreen().frame(minWidth: 960, minHeight: 640).preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 780)
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// 計器の色と文字
enum Ink {
    static let deep = Color(red: 0.012, green: 0.045, blue: 0.062)
    static let main = Color(red: 0.88, green: 0.96, blue: 0.96)
    static let sub = Color(red: 0.55, green: 0.70, blue: 0.72)
    static let line = Color(red: 0.45, green: 0.75, blue: 0.76).opacity(0.22)
    static let glow = Color(red: 0.50, green: 0.92, blue: 0.86)
    static let alert = Color(red: 1.0, green: 0.52, blue: 0.40)
    static func of(_ g: Genome) -> Color { let c = Lens.tint(g); return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    static func of(_ r: Role) -> Color { var g = Genome.first; g[.pigment] = r == .producer ? 0.8 : 0; g[.jaw] = r == .hunter ? 0.8 : 0; return of(g) }
}
extension Font {
    static func ink(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w).monospacedDigit() }
}

enum Page { case lens, book, tree }

struct MicroScreen: View {
    @StateObject private var store = OceanStore()
    @AppStorage(Bell.mutedKey) private var muted = false
    @State private var page = Page.lens
    @State private var picked: Int?
    @State private var asking = false
    /// 海だけを、画面いっぱいに見る
    @State private var theater = false
    @State private var awake = true
    @State private var stirred = Date()
    private var panel: CGFloat { theater ? 0 : 288 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Ink.deep
            Microscope(store: store, panel: panel, fill: theater, covered: page != .lens)
            HStack(spacing: 0) {
                ZStack {
                    if page == .lens { lensInfo.opacity(theater && !awake ? 0 : 1).allowsHitTesting(!theater || awake).animation(.easeInOut(duration: 0.35), value: awake) } else {
                        Ink.deep.opacity(0.97).contentShape(Rectangle())
                        Group {
                            if page == .book { BookView(store: store, slow: store.slow, picked: $picked, back: { page = .lens }) { page = .lens; store.observe(species: $0) } }
                            else { TreeView(store: store, slow: store.slow, back: { page = .lens }) { picked = $0; page = .book } }
                        }
                        .padding(.top, 40).padding([.horizontal, .bottom], 22)
                    }
                }
                if !theater { Gauges(store: store).frame(width: panel).environment(\.frost, Frost(day: store.day)).environment(\.colorScheme, store.day ? .light : .dark) }
            }
            keys
        }
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: Stage.touched)) { _ in stir() }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { now in
            guard theater, awake, page == .lens, !asking, now.timeIntervalSince(stirred) > 2.5 else { return }
            awake = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.view?.window.map(Stage.leave) }
        .alert("新しい海をはじめる？", isPresented: $asking) {
            Button("はじめる", role: .destructive) { store.startOver(); page = .lens; picked = nil }
            Button("やめる", role: .cancel) {}
        } message: { Text("いまの海と、種の記録はすべて消えます。") }
    }

    private func stir() { stirred = Date(); if !awake { awake = true } }
    private func toggleTheater() {
        stir()
        guard let w = store.view?.window else { return }
        // macOS の全画面からは、先に出てもらう
        if !theater, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil); return }
        theater.toggle()
        if theater { page = .lens; picked = nil; store.select(nil); Stage.enter(w) } else { Stage.leave(w) }
    }

    private var lensInfo: some View {
        ZStack {
            VStack {
                if let k = store.stirring { Banner(store: store, pulse: store.pulse, kind: k) }
                if let n = store.toast {
                    Button { if let s = n.species { picked = store.ocean.knownSpecies(s); page = .book } } label: {
                        Text(n.text).font(.ink(12)).foregroundStyle(n.sort == .gone ? Ink.sub : Ink.main)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(Ink.deep.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain).focusable(false).transition(.opacity)
                }
                Spacer()
            }
            .padding(.top, 34).animation(.easeInOut(duration: 0.4), value: store.toast?.id)
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    ScaleMark(store: store, lens: store.lens)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 10) {
                        if let f = store.photo { print(f).transition(.opacity) }
                        controls
                    }
                    .animation(.easeOut(duration: 0.25), value: store.photo)
                }
            }
            .padding(18)
        }
    }

    private func print(_ f: OceanStore.Photo) -> some View {
        Button { if let u = f.url { NSWorkspace.shared.activateFileViewerSelecting([u]) } } label: {
            HStack(spacing: 10) {
                if let i = f.image { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(height: 74).border(Ink.main.opacity(0.8), width: 1) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.message).font(.ink(12, .medium)).foregroundStyle(Ink.main)
                    if f.url != nil { Text("Finder で見る").font(.ink(11)).foregroundStyle(Ink.glow) }
                }
            }
            .padding(9).background(Ink.deep.opacity(0.9), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }.buttonStyle(.plain).focusable(false)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            tool("minus.magnifyingglass", "倍率を下げる") { store.view?.zoom(by: 1 / 1.5) }
            tool("plus.magnifyingglass", "倍率を上げる") { store.view?.zoom(by: 1.5) }
            Divider().frame(height: 18).padding(.horizontal, 5)
            tool(store.running ? "pause.fill" : "play.fill", store.running ? "止める" : "動かす") { store.running.toggle() }
            Button { store.speed = OceanStore.speeds[(OceanStore.speeds.firstIndex(of: store.speed)! + 1) % 3] } label: {
                Text("×\(store.speed)").font(.ink(13, .medium)).frame(width: 38, height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).focusable(false).help("時間のはやさ")
            Divider().frame(height: 18).padding(.horizontal, 5)
            Button { store.electron.toggle() } label: {
                Text("電顕").font(.ink(12, .medium)).frame(width: 42, height: 24)
                    .foregroundStyle(store.electron ? Ink.deep : Ink.main)
                    .background(store.electron ? Ink.main : .clear, in: RoundedRectangle(cornerRadius: 5)).contentShape(Rectangle())
            }.buttonStyle(.plain).focusable(false).help("電子顕微鏡で見る（E）").accessibilityAddTraits(store.electron ? .isSelected : [])
            tool("camera", "いまの視野を撮影する（P）") { store.shoot() }
            Divider().frame(height: 18).padding(.horizontal, 5)
            tool("square.grid.2x2", "種の図鑑") { picked = nil; page = .book }
            tool("arrow.triangle.branch", "系統樹") { page = .tree }
            tool(muted ? "speaker.slash" : "speaker.wave.2", muted ? "音を出す" : "音を消す") { muted.toggle() }
            tool("arrow.counterclockwise", "新しい海をはじめる") { asking = true }
            Divider().frame(height: 18).padding(.horizontal, 5)
            tool(theater ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", theater ? "計器のある画面にもどる（F）" : "海だけを全画面で見る（F）") { toggleTheater() }
        }
        .foregroundStyle(Ink.main).padding(.horizontal, 8).padding(.vertical, 3)
        .background(Ink.deep.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.line))
    }
    private func tool(_ icon: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 13)).frame(width: 32, height: 30).contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).help(help).accessibilityLabel(help)
    }
    private var keys: some View {
        Group {
            Button("") { store.running.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("") { store.nextSpeed() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { store.nextSpeed(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { toggleTheater() }.keyboardShortcut("f", modifiers: [])
            Button("") { store.electron.toggle() }.keyboardShortcut("e", modifiers: [])
            Button("") { if page == .lens { store.shoot() } }.keyboardShortcut("p", modifiers: [])
            Button("") {
                if picked != nil, page == .book { picked = nil } else if page != .lens { page = .lens }
                else if store.selectedID != nil { store.select(nil) } else if theater { toggleTheater() } else { store.view?.resetZoom() }
            }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

/// 窓を画面いっぱいに広げる。macOS の全画面は、設定によって上にメニューバーが残るので使わない
@MainActor enum Stage {
    private static var before: (frame: NSRect, style: NSWindow.StyleMask)?
    /// マウスがさわられた合図。全画面のあいだだけ見はる
    static let touched = Notification.Name("Stage.touched")
    private static var watch: Any?
    static func enter(_ w: NSWindow) {
        guard before == nil, let screen = w.screen else { return }
        before = (w.frame, w.styleMask)
        NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
        w.styleMask = [.borderless, .resizable, .fullSizeContentView]
        w.setFrame(screen.frame, display: true)
        w.makeKeyAndOrderFront(nil)
        w.acceptsMouseMovedEvents = true
        watch = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .scrollWheel, .magnify]) { e in
            NotificationCenter.default.post(name: touched, object: nil)
            return e
        }
    }
    static func leave(_ w: NSWindow) {
        guard let b = before else { return }
        before = nil
        watch.map(NSEvent.removeMonitor); watch = nil
        w.styleMask = b.style
        w.setFrame(b.frame, display: true)
        NSApp.presentationOptions = []
        w.makeKeyAndOrderFront(nil)
    }
}

/// できごとの名前と、のこり時間
struct Banner: View {
    let store: OceanStore
    @ObservedObject var pulse: Signal
    let kind: Upheaval
    var body: some View {
        let c = kind == .bloom ? Ink.glow : Ink.alert
        VStack(spacing: 5) {
            Label(kind.name, systemImage: kind.icon).font(.ink(14, .semibold)).foregroundStyle(c)
            Meter(value: (store.ocean.event?.age ?? kind.length) / kind.length, base: nil, color: c).frame(width: 170, height: 4)
        }
        .padding(.horizontal, 16).padding(.vertical, 9).background(Ink.deep.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
    }
}
/// 倍率と目盛り
struct ScaleMark: View {
    let store: OceanStore
    @ObservedObject var lens: Signal
    var body: some View {
        let s = store.view?.scale ?? 1, unit: Double = s > 4 ? 20 : s > 1.8 ? 50 : 100
        VStack(alignment: .leading, spacing: 4) {
            Text("倍率 ×\(store.view?.magnification ?? 400)").font(.ink(12))
            HStack(spacing: 6) { Rectangle().frame(width: unit * s, height: 1.5); Text("\(Int(unit / 5)) µm").font(.ink(10)) }
        }
        .foregroundStyle(Ink.main.opacity(0.8)).allowsHitTesting(false)
    }
}

// MARK: - 計器

/// 計器の列。動くところだけが、それぞれ描きなおされる
struct Gauges: View {
    @Environment(\.frost) private var frost
    let store: OceanStore
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Census(store: store, pulse: store.pulse)
            VStack(alignment: .leading, spacing: 6) {
                title("種ごとの数の移り変わり")
                History(graph: store.graph).frame(height: 104)
                RoleCount(store: store, pulse: store.pulse)
            }
            thaw
            Subject(store: store, pulse: store.pulse)
            thaw
            Experiment(store: store, dial: store.dial, busy: store.stirring != nil)
            Spacer(minLength: 0)
        }
        .foregroundStyle(frost.main)
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(TownSky(store: store, pulse: store.pulse))
        .overlay(alignment: .leading) { Rectangle().fill(frost.snow.opacity(0.16)).frame(width: 1) }
    }
    /// 両はしが消える、うすい線
    private var thaw: some View { LinearGradient(colors: [.clear, frost.snow.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1) }
}
struct Title: View {
    let text: String
    @Environment(\.frost) private var frost
    var body: some View { Text(text).font(.mincho(12)).foregroundStyle(frost.sub) }
}
@MainActor func title(_ s: String) -> some View { Title(text: s) }

struct Census: View {
    @Environment(\.frost) private var frost
    let store: OceanStore
    @ObservedObject var pulse: Signal
    var body: some View {
        let o = store.ocean
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("第").font(.mincho(12)).foregroundStyle(frost.sub)
                Text(o.generation.formatted()).font(.mincho(30))
                Text("世代").font(.mincho(12)).foregroundStyle(frost.sub)
                Spacer()
                Text(OceanStore.clock(o.time)).font(.mincho(12)).foregroundStyle(frost.sub)
            }
            HStack(spacing: 12) {
                Text("個体 \(o.cells.count)"); Text("種 \(store.living.count)"); Text("絶滅 \(o.species.filter { $0.known && $0.gone != nil }.count)")
                Spacer()
                Button { store.day.toggle() } label: { Image(systemName: store.day ? "sun.max" : "moon.stars").font(.system(size: 13)).frame(width: 26, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).focusable(false).help(store.day ? "夜にする" : "昼にする").accessibilityLabel(store.day ? "夜にする" : "昼にする").padding(.trailing, -5).padding(.vertical, -4)
            }.font(.mincho(12)).foregroundStyle(frost.sub)
        }
    }
}
struct RoleCount: View {
    @Environment(\.frost) private var frost
    let store: OceanStore
    @ObservedObject var pulse: Signal
    var body: some View {
        let last = store.ocean.history.last
        HStack(spacing: 12) {
            ForEach(Role.allCases, id: \.self) { r in
                HStack(spacing: 4) { Circle().fill(frost.ink(Ink.of(r))).frame(width: 7, height: 7); Text("\(r.name) \(last?.roles[r.rawValue] ?? 0)") }
            }
        }.font(.mincho(12)).foregroundStyle(frost.sub)
    }
}
/// 選んだ1匹か、みんなの平均
struct Subject: View {
    @Environment(\.frost) private var frost
    @ObservedObject var store: OceanStore
    @ObservedObject var pulse: Signal
    var body: some View { if let c = store.selected { individual(c) } else { average(store.ocean) } }

    private func individual(_ c: Cell) -> some View {
        let s = store.ocean.species[store.ocean.knownSpecies(c.species)]
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(s.name).font(.system(size: 15, weight: .medium, design: .serif)).italic().lineLimit(1)
                Spacer()
                Button { store.select(nil) } label: { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(.plain).focusable(false).accessibilityLabel("観察をやめる")
            }
            Text("\(c.role.name)　第\(c.generation)世代　分裂 \(c.children)回" + (c.role == .hunter ? "　捕食 \(c.eaten)" : "") + (c.sick > 0 ? "　感染中" : "")).font(.mincho(12)).foregroundStyle(c.sick > 0 ? Ink.alert : frost.sub)
            bar("体力", c.energy / c.capacity, frost.main)
            FrostBars(genome: c.genome, base: nil)
        }
    }
    private func average(_ o: Ocean) -> some View {
        var g = Genome(v: .zero)
        for c in o.cells { g.v += c.genome.v / Float(max(1, o.cells.count)) }
        return VStack(alignment: .leading, spacing: 7) {
            title("遺伝子の平均（細い線は最初の生物）")
            FrostBars(genome: g, base: .first)
        }
    }
    private func bar(_ n: String, _ v: Double, _ c: Color) -> some View { FrostBar(label: n, value: v, base: nil, color: c) }
}
struct Experiment: View {
    @Environment(\.frost) private var frost
    let store: OceanStore
    @ObservedObject var dial: Signal
    let busy: Bool
    var body: some View {
        let o = store.ocean
        VStack(alignment: .leading, spacing: 5) {
            title("実験")
            slider("水温", \.temperature, -8...8, nil)
            slider("光", \.light, 0...2, "\(Int((o.light * 100).rounded()))%")
            slider("栄養", \.nutrients, 0.2...2.5, "\(Int((o.nutrients * 100).rounded()))%")
            slider("変異率", \.mutation, 0...4, String(format: "×%.1f", o.mutation))
            HStack {
                Menu {
                    ForEach(Upheaval.allCases, id: \.self) { k in Button { store.cause(k) } label: { Label(k.name, systemImage: k.icon) } }
                } label: {
                    Text("できごとを起こす").font(.mincho(12)).foregroundStyle(frost.main).padding(.horizontal, 11).padding(.vertical, 5)
                        .background(frost.snow.opacity(0.09), in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(frost.snow.opacity(0.18)))
                        .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false).disabled(busy).opacity(busy ? (frost.day ? 0.85 : 0.45) : 1)
                Spacer()
                Toggle("自然に起きる", isOn: Binding(get: { o.upheavals }, set: { store.setUpheavals($0) })).toggleStyle(WindowToggle()).font(.mincho(12)).foregroundStyle(frost.sub).focusable(false)
            }.padding(.top, 5)
        }
    }
    private func slider(_ n: String, _ k: ReferenceWritableKeyPath<Ocean, Double>, _ r: ClosedRange<Double>, _ text: String?) -> some View {
        HStack(spacing: 8) {
            Text(n).font(.mincho(12)).foregroundStyle(frost.sub).frame(width: 40, alignment: .leading)
            SnowSlider(label: n, value: Binding(get: { store.ocean[keyPath: k] }, set: { store.set(k, $0) }), range: r)
            Group { if let text { Text(text).font(.mincho(12)) } else { WaterText(store: store, pulse: store.pulse) } }.frame(width: 48, alignment: .trailing)
        }
    }
}
/// できごとのあいだは、つまみの値とちがう、ほんとうの水温を出す
struct WaterText: View {
    let store: OceanStore
    @ObservedObject var pulse: Signal
    var body: some View { Text(String(format: "%+.1f℃", store.ocean.water)).font(.mincho(12)) }
}

struct FrostBars: View {
    let genome: Genome, base: Genome?
    var body: some View {
        VStack(spacing: 3) { ForEach(Gene.shown, id: \.self) { k in FrostBar(label: k.label, value: genome[k], base: base?[k], color: Ink.of(genome)).help(k.note) } }
    }
}

struct Bars: View {
    let genome: Genome, base: Genome?
    var body: some View {
        VStack(spacing: 6) { ForEach(Gene.shown, id: \.self) { k in GeneBar(label: k.label, value: genome[k], base: base?[k], color: Ink.of(genome)).help(k.note) } }
    }
}
struct GeneBar: View {
    let label: String, value: Double, base: Double?, color: Color
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.ink(11)).foregroundStyle(Ink.sub).frame(width: 40, alignment: .leading)
            Meter(value: value, base: base, color: color).frame(height: 5)
            Text("\(Int((value * 100).rounded()))").font(.ink(11)).frame(width: 24, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue("\(Int((value * 100).rounded()))")
    }
}

/// 横棒。軽くするために、1枚の絵として描く
struct Meter: View {
    let value: Double, base: Double?, color: Color
    var body: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Ink.line.opacity(0.7)))
            c.fill(Path(CGRect(x: 0, y: 0, width: s.width * min(1, max(0, value)), height: s.height)), with: .color(color))
            if let base { c.fill(Path(CGRect(x: s.width * base - 0.75, y: 0, width: 1.5, height: s.height)), with: .color(Ink.main)) }
        }
    }
}

/// 種ごとの数を積み重ねたグラフ
struct History: View {
    @ObservedObject var graph: Graph
    var body: some View {
        Group { if let i = graph.image { Image(decorative: i, scale: 2).resizable() } else { Color.clear } }
            .accessibilityElement().accessibilityLabel("種ごとの数の移り変わり")
    }

    nonisolated static func draw(_ history: [Moment], _ species: [Species], day: Bool) -> CGImage? {
        let w = 504, h = 208, size = CGSize(width: w, height: h)
        guard history.count > 1, let end = history.last?.time,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let most = max(60, history.map { $0.counts.values.reduce(0, +) }.max() ?? 1), top = Double(most) * 1.25   // 上のあきに、いちばん多かった数を書く
        let ids = Set(history.flatMap { $0.counts.keys }).sorted { (species[$0].genome.role.rawValue, $0) < (species[$1].genome.role.rawValue, $1) }
        let x = history.map { size.width * $0.time / end }
        var floor = [Double](repeating: 0, count: history.count)
        for id in ids {
            let upper = history.indices.map { floor[$0] + Double(history[$0].counts[id] ?? 0) }, p = CGMutablePath()
            p.move(to: CGPoint(x: x[0], y: size.height * floor[0] / top))
            for i in history.indices { p.addLine(to: CGPoint(x: x[i], y: size.height * upper[i] / top)) }
            for i in history.indices.reversed() { p.addLine(to: CGPoint(x: x[i], y: size.height * floor[i] / top)) }
            let t = Lens.tint(species[id].genome)
            func f(_ v: Float) -> CGFloat { day ? max(0, CGFloat(v) * 0.95 - 0.16) : CGFloat(v) }
            c.addPath(p); c.setFillColor(CGColor(srgbRed: f(t.x), green: f(t.y), blue: f(t.z), alpha: 0.55)); c.fillPath()
            c.addPath(p); c.setStrokeColor(day ? CGColor(srgbRed: 0.97, green: 0.98, blue: 1, alpha: 1) : CGColor(srgbRed: 0.07, green: 0.09, blue: 0.16, alpha: 1)); c.setLineWidth(1); c.strokePath()
            floor = upper
        }
        let ridge = CGMutablePath()
        for i in history.indices { let q = CGPoint(x: x[i], y: size.height * floor[i] / top); i == 0 ? ridge.move(to: q) : ridge.addLine(to: q) }
        c.addPath(ridge); c.setStrokeColor(day ? CGColor(srgbRed: 0.42, green: 0.50, blue: 0.65, alpha: 0.95) : CGColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 0.95)); c.setLineWidth(3.5); c.setLineJoin(.round); c.strokePath()
        c.setFillColor(day ? CGColor(srgbRed: 0.42, green: 0.50, blue: 0.65, alpha: 0.35) : CGColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 0.25)); c.fill(CGRect(x: 0, y: 0, width: w, height: 2))
        let label = NSAttributedString(string: "\(most)", attributes: [.font: NSFont(name: "HiraMinProN-W3", size: 20) ?? .systemFont(ofSize: 20), .foregroundColor: day ? NSColor(srgbRed: 0.39, green: 0.45, blue: 0.56, alpha: 1) : NSColor(srgbRed: 0.75, green: 0.86, blue: 0.87, alpha: 1)])
        c.textPosition = CGPoint(x: 3, y: h - 19)
        CTLineDraw(CTLineCreateWithAttributedString(label), c)
        return c.makeImage()
    }
}
