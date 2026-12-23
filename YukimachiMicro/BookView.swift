import SwiftUI

struct Portrait: View {
    let species: Species
    @AppStorage("electron") private var electron = false
    var body: some View {
        if let i = Lens.shared.portrait(species.genome, key: "\(species.id)", electron: electron) { Image(decorative: i, scale: 2).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 5)) }
    }
}

/// 種の図鑑
struct BookView: View {
    let store: OceanStore
    @ObservedObject var slow: Signal
    @Binding var picked: Int?
    let back: () -> Void
    let observe: (Int) -> Void

    var body: some View {
        let living = store.living, known = store.ocean.species.filter(\.known)
        if let p = picked, p < store.ocean.species.count { detail(store.ocean.species[p], living[p] ?? 0) } else {
            let list = known.sorted { (living[$0.id] ?? 0, $0.born) > (living[$1.id] ?? 0, $1.born) }
            VStack(alignment: .leading, spacing: 14) {
                header("種の図鑑", "いまいる種 \(living.count)　これまでの種 \(known.count)", back)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 10)], spacing: 10) {
                        ForEach(list) { s in
                            Button { picked = s.id } label: {
                                VStack(spacing: 3) {
                                    Portrait(species: s).frame(height: 84).opacity(living[s.id] == nil ? 0.4 : 1)
                                    Text(s.name).font(.system(size: 11.5, design: .serif)).italic().lineLimit(1).minimumScaleFactor(0.8)
                                    Text(living[s.id].map { "\($0)個体" } ?? "絶滅").font(.ink(10)).foregroundStyle(Ink.sub)
                                }
                                .foregroundStyle(living[s.id] == nil ? Ink.sub : Ink.main)
                                .padding(8).frame(maxWidth: .infinity).contentShape(Rectangle())
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Ink.line))
                            }.buttonStyle(.plain).focusable(false)
                        }
                    }.padding(1)
                }
            }
        }
    }

    private func detail(_ s: Species, _ n: Int) -> some View {
        let o = store.ocean, up = s.parent.map { o.species[o.knownSpecies($0)] }
        return VStack(alignment: .leading, spacing: 16) {
            Button { picked = nil } label: { Label("図鑑にもどる", systemImage: "chevron.left").font(.ink(12)).contentShape(Rectangle()) }.buttonStyle(.plain).focusable(false).foregroundStyle(Ink.sub)
            HStack(alignment: .top, spacing: 26) {
                Portrait(species: s).frame(width: 250, height: 250).overlay(RoundedRectangle(cornerRadius: 6).stroke(Ink.line))
                VStack(alignment: .leading, spacing: 10) {
                    Text(s.name).font(.system(size: 25, design: .serif)).italic()
                    Text("\(s.genome.role.name)　" + (n > 0 ? "いま \(n)個体" : "絶滅")).font(.ink(13)).foregroundStyle(n > 0 ? Ink.glow : Ink.sub)
                    Text("出現 \(OceanStore.clock(s.born))" + (s.gone.map { "　絶滅 \(OceanStore.clock($0))" } ?? "") + "　最大 \(max(s.peak, n))個体　累計 \(s.total)個体").font(.ink(12)).foregroundStyle(Ink.sub)
                    Text(Self.about(s.genome)).font(.ink(13)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    Bars(genome: s.genome, base: up?.genome).frame(maxWidth: 330).padding(.top, 4)
                    if let up {
                        HStack(spacing: 6) {
                            Text("祖先").font(.ink(12)).foregroundStyle(Ink.sub)
                            Button { picked = up.id } label: { Text(up.name).font(.system(size: 13, design: .serif)).italic().underline() }.buttonStyle(.plain).focusable(false)
                            Text("（細い線が祖先の値）").font(.ink(11)).foregroundStyle(Ink.sub)
                        }
                    }
                    if n > 0 { Button("顕微鏡で見る") { observe(s.id) }.controlSize(.regular).focusable(false).padding(.top, 4) }
                }
            }
            Spacer(minLength: 0)
        }.foregroundStyle(Ink.main).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 数字から、くらしぶりを文にする
    static func about(_ g: Genome) -> String {
        var a: [String] = []
        switch g.role {
        case .producer: a.append("氷の割れ目からさす光を集めて生きる。")
        case .grazer: a.append("水にただよう栄養のつぶを集めて食べる。")
        case .hunter: a.append("ほかの生物をおそって食べる。")
        }
        if g[.size] > 0.6 { a.append("体は大きく、おそわれにくい。") } else if g[.size] < 0.16 { a.append("とても小さく、わずかな栄養でも増える。") }
        if g[.flagella] > 0.6 { a.append("長いべん毛で速く泳ぐ。") } else if g[.flagella] < 0.15 { a.append("ほとんど泳がず、ただよっている。") }
        if g[.cilia] > 0.6 { a.append("体をおおうせん毛で、すばやく向きを変える。") }
        if g[.spine] > 0.4 { a.append("とげで身を守る。") }
        if g[.sense] > 0.65 { a.append("眼点がよく発達し、遠くの気配に気づく。") }
        if g.preferred < -2.5 { a.append("凍るような水に強い。") } else if g.preferred > 4 { a.append("熱水のそばのような、あたたかい水をこのむ。") }
        return a.joined()
    }
}

@MainActor func header(_ t: String, _ s: String, _ back: @escaping () -> Void) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
        Text(t).font(.ink(20, .medium)).foregroundStyle(Ink.main)
        Text(s).font(.ink(12)).foregroundStyle(Ink.sub)
        Spacer()
        Button(action: back) { Label("顕微鏡にもどる", systemImage: "xmark").font(.ink(12)).contentShape(Rectangle()) }.buttonStyle(.plain).focusable(false).foregroundStyle(Ink.main).help("esc")
    }
}

/// 系統樹。左がむかし、右がいま
struct TreeView: View {
    let store: OceanStore
    @ObservedObject var slow: Signal
    let back: () -> Void
    let open: (Int) -> Void
    private let row: CGFloat = 32, label: CGFloat = 215
    private struct Lane: Identifiable { let id: Int; let species: Species; let parent: Int?; let end: Double; let count: Int }

    private func lanes() -> (list: [Lane], hidden: Int) {
        let o = store.ocean, living = store.living, known = o.species.filter(\.known)
        func ancestor(_ s: Species) -> Int? { s.parent.map(o.knownSpecies) }
        // 多すぎるときは、小さな枝をはぶく（いまいる種と、その先祖は残す）
        var keep = Set(known.filter { living[$0.id] != nil || $0.parent == nil }.map(\.id))
        for s in known.sorted(by: { $0.peak > $1.peak }) where keep.count < 45 { keep.insert(s.id) }
        for id in keep {
            var a = ancestor(o.species[id])
            while let q = a, keep.insert(q).inserted { a = ancestor(o.species[q]) }
        }
        var children = [Int: [Species]](), roots: [Species] = []
        for s in known where keep.contains(s.id) { if let a = ancestor(s) { children[a, default: []].append(s) } else { roots.append(s) } }
        var out: [Lane] = []
        func visit(_ s: Species) {
            let n = living[s.id] ?? 0
            out.append(Lane(id: s.id, species: s, parent: ancestor(s), end: n > 0 ? o.time : (s.gone ?? o.time), count: n))
            for c in (children[s.id] ?? []).sorted(by: { $0.born > $1.born }) { visit(c) }
        }
        roots.forEach(visit)
        return (out, known.count - keep.count)
    }

    var body: some View {
        let (list, hidden) = lanes(), place = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1.id, $0) })
        VStack(alignment: .leading, spacing: 12) {
            header("系統樹", "左がむかし、右がいま" + (hidden > 0 ? "（小さな枝 \(hidden) は省略）" : ""), back)
            GeometryReader { geo in
                let span = max(120, geo.size.width - label - 14), now = max(1, store.ocean.time)
                let x = { (t: Double) in 6 + CGFloat(t / now) * span }, y = { (i: Int) in CGFloat(i) * row + row / 2 }
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, _ in
                            for (i, l) in list.enumerated() {
                                let c = Ink.of(l.species.genome)
                                if let a = l.parent, let j = place[a] {
                                    ctx.stroke(Path { $0.move(to: CGPoint(x: x(l.species.born), y: y(j))); $0.addLine(to: CGPoint(x: x(l.species.born), y: y(i))) }, with: .color(Ink.sub.opacity(0.5)), lineWidth: 1)
                                }
                                ctx.stroke(Path { $0.move(to: CGPoint(x: x(l.species.born), y: y(i))); $0.addLine(to: CGPoint(x: max(x(l.species.born) + 2, x(l.end)), y: y(i))) },
                                           with: .color(c.opacity(l.count > 0 ? 1 : 0.4)), style: StrokeStyle(lineWidth: 1.5 + min(9, CGFloat(l.species.peak) * 0.07), lineCap: .round))
                            }
                        }.frame(width: geo.size.width, height: CGFloat(list.count) * row)
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, l in
                            Button { open(l.id) } label: {
                                HStack(spacing: 4) {
                                    Portrait(species: l.species).frame(width: 32, height: 32)
                                    Text(l.species.name).font(.system(size: 11.5, design: .serif)).italic().lineLimit(1)
                                    if l.count > 0 { Text("\(l.count)").font(.ink(10)).foregroundStyle(Ink.glow) }
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(l.count > 0 ? Ink.main : Ink.sub).opacity(l.count > 0 ? 1 : 0.7)
                                .frame(width: label, height: row).contentShape(Rectangle())
                            }.buttonStyle(.plain).focusable(false).help("図鑑で見る").offset(x: x(l.end) + 7, y: CGFloat(i) * row)
                        }
                    }
                }
            }
        }
    }
}
