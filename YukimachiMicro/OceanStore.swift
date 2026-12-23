import AppKit

/// 「変わったよ」の合図。必要な計器だけが聞く
final class Signal: ObservableObject { func send() { objectWillChange.send() } }
final class Graph: ObservableObject { @Published var image: CGImage? }

/// 海を動かして、画面へ伝える
@MainActor
final class OceanStore: ObservableObject {
    static let speeds = [1, 5, 25]
    private(set) var ocean: Ocean
    weak var view: MicroscopeView?

    /// 数字の計器（1秒に3回）、図鑑と系統樹（2秒に1回）、倍率、実験のつまみ
    let pulse = Signal(), slow = Signal(), lens = Signal(), dial = Signal(), graph = Graph()
    @Published private(set) var stirring: Upheaval?
    @Published var running = true
    @Published var speed = 1
    @Published private(set) var selectedID: Int?
    @Published private(set) var toast: News?

    /// 電子顕微鏡で見る
    @Published var electron = UserDefaults.standard.bool(forKey: "electron") { didSet { UserDefaults.standard.set(electron, forKey: "electron") } }
    /// 右の計器の、昼と夜
    @Published var day = UserDefaults.standard.bool(forKey: "day") { didSet { UserDefaults.standard.set(day, forKey: "day"); nextGraph = 0 } }
    struct Photo: Equatable { let url: URL?, image: CGImage?, message: String }
    @Published private(set) var photo: Photo?
    private var photoUntil = Date.distantPast

    private var timer: Timer?, last = CACurrentMediaTime(), owed = 0.0, nextBeat = 0.0, nextSlow = 0.0, nextGraph = 0.0, nextSave = CACurrentMediaTime() + 60, drawing = false, newsSeen = 0, toastUntil = Date.distantPast
    /// 確認用（-trial 分 をつけて開く）。その分だけ進めた海を見せ、記録は読み書きしない
    private static let trial: Int? = UserDefaults.standard.object(forKey: "trial").flatMap { Int("\($0)") }

    private static let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("YukimachiMicro")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ocean.json")
    }()

    init() {
        if let m = Self.trial {
            ocean = Ocean(seed: 4)
            for _ in 0..<(m * 1800) { ocean.step(); ocean.traces = [] }
            // -cause 番号 もつけると、そのできごとの、いちばん強いところから見せる
            if let k = UserDefaults.standard.object(forKey: "cause").flatMap({ Int("\($0)") }).flatMap(Upheaval.init) {
                while ocean.event != nil { ocean.step() }
                ocean.begin(k)
                for _ in 0..<(k == .impact ? 75 : 300) { ocean.step() }
            }
        } else { ocean = Self.load() ?? Ocean(seed: .random(in: 0 ... .max)) }
        newsSeen = ocean.news.last?.id ?? 0
        // 画面に合わせて view が advance を呼ぶ。窓が隠れているあいだは、これがかわりに進める
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self, CACurrentMediaTime() - self.last > 0.15 { self.advance(); self.ocean.traces = [] } } }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save(wait: true) }
        }
    }
    private static func load() -> Ocean? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        do { return try JSONDecoder().decode(Ocean.self, from: data) } catch {
            // 読めない記録は、上書きせずによけておく
            NSLog("YukimachiMicro: load failed: \(error)")
            try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent("ocean-\(Int(Date().timeIntervalSince1970)).json"))
            return nil
        }
    }
    private static let disk = DispatchQueue(label: "disk", qos: .utility)
    func save(wait: Bool = false) {
        guard Self.trial == nil else { return }
        do {
            let data = try JSONEncoder().encode(ocean)
            let write = { do { try data.write(to: Self.file, options: .atomic) } catch { NSLog("YukimachiMicro: save failed: \(error)") } }
            if wait { Self.disk.sync(execute: write) } else { Self.disk.async(execute: write) }
        } catch { NSLog("YukimachiMicro: save failed: \(error)") }
    }

    /// たった時間のぶんだけ海を進める。返すのは、つぎの1こままでの半端（0〜1）
    @discardableResult
    func advance() -> Double {
        let now = CACurrentMediaTime(), passed = min(0.2, now - last)
        last = now
        if running {
            owed += passed / Ocean.dt * Double(speed)
            while owed >= 1 {
                ocean.step()
                owed -= 1
                // まにあわないときは、画面のなめらかさを先にする
                if CACurrentMediaTime() - now > 0.012 { owed = min(owed, 0.99); break }
            }
        }
        if stirring != ocean.event?.kind { stirring = ocean.event?.kind }
        if now > nextBeat {
            nextBeat = now + 0.33
            announce()
            if let id = selectedID, !ocean.cells.contains(where: { $0.id == id }) { selectedID = nil }
            if photo != nil, Date() > photoUntil { photo = nil }
            pulse.send()
        }
        if now > nextSlow { nextSlow = now + 2; slow.send() }
        if now > nextGraph { nextGraph = now + 1; plot() }
        if now > nextSave { nextSave = now + 60; save() }
        return owed
    }
    /// グラフは裏で描いて、できた絵だけを渡す
    private func plot() {
        guard !drawing else { return }
        drawing = true
        let h = ocean.history, s = ocean.species, day = day
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let i = History.draw(h, s, day: day)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.graph.image = i; self?.drawing = false } }
        }
    }
    private func announce() {
        let fresh = ocean.news.filter { $0.id > newsSeen }
        if let n = fresh.last(where: { $0.sort == .event || $0.sort == .end }) ?? fresh.last(where: { $0.sort == .born }) ?? fresh.last {
            newsSeen = fresh.last?.id ?? n.id
            toast = n
            toastUntil = Date().addingTimeInterval(5)
            if n.sort == .born, speed < 25 { Bell.shared.chime() }
            if n.sort == .event, let e = ocean.event { Dread.shared.play(e.kind == .impact ? .crack : .rumble) }
        } else if toast != nil, Date() > toastUntil { toast = nil }
    }

    // MARK: 実験

    func select(_ id: Int?) { selectedID = selectedID == id ? nil : id }
    func observe(species s: Int) {
        guard let c = ocean.cells.filter({ ocean.knownSpecies($0.species) == s }).randomElement() else { return }
        selectedID = c.id
        view?.look(at: c, zoom: 3)
    }
    func lensMoved() { lens.send() }
    func nextSpeed(_ d: Int = 1) { speed = Self.speeds[min(Self.speeds.count - 1, max(0, (Self.speeds.firstIndex(of: speed) ?? 0) + d))] }
    func cause(_ k: Upheaval) { ocean.begin(k); stirring = ocean.event?.kind }
    func set(_ k: ReferenceWritableKeyPath<Ocean, Double>, _ v: Double) { ocean[keyPath: k] = v; dial.send() }
    func setUpheavals(_ on: Bool) { ocean.upheavals = on; dial.send() }
    /// いまの視野を撮って、ピクチャに保存する
    func shoot() {
        guard let v = view, let shot = v.shoot() else { return }
        let name: String, note: String
        if let c = selected {
            name = ocean.species[ocean.knownSpecies(c.species)].name
            note = "\(c.role.name)　第\(c.generation)世代　" + (electron ? "走査電子像" : "蛍光像")
        } else {
            name = "氷下の群集"
            note = "\(living.count)種 \(ocean.cells.count)個体　第\(ocean.generation)世代　" + (electron ? "走査電子像" : "蛍光像")
        }
        do {
            let url = try Darkroom.print(shot, name: name, latin: selected != nil, note: note, magnification: v.magnification, scale: v.scale, width: v.bounds.width - v.panel)
            photo = Photo(url: url, image: shot, message: "撮影しました")
        } catch {
            NSLog("YukimachiMicro: photo failed: \(error)")
            photo = Photo(url: nil, image: nil, message: "保存できませんでした")
        }
        photoUntil = Date().addingTimeInterval(6)
    }
    func startOver() {
        ocean = Ocean(seed: .random(in: 0 ... .max))
        newsSeen = ocean.news.last?.id ?? 0
        toast = nil; selectedID = nil
        Lens.shared.forget(); view?.forget()
        save()
        pulse.send(); dial.send(); plot()
    }

    var selected: Cell? { selectedID.flatMap { id in ocean.cells.first { $0.id == id } } }
    /// 名のある種ごとの、いまの数
    var living: [Int: Int] {
        var n = [Int: Int]()
        for c in ocean.cells { n[ocean.knownSpecies(c.species), default: 0] += 1 }
        return n
    }
    static func clock(_ t: Double) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
