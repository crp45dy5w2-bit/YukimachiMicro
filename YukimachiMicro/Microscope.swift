import MetalKit
import SwiftUI

/// 顕微鏡の視野。見る場所と倍率も、ここで持つ
final class MicroscopeView: MTKView {
    weak var store: OceanStore?
    var panel: CGFloat = 0, covered = false
    /// 海で画面をうめる（はみ出したところは、動かすと見える）
    var fill = false { didSet { if fill != oldValue { zoom = 1; clamp(); store?.lensMoved() } } }
    private var center = CGPoint(x: Ocean.width / 2, y: Ocean.height / 2), zoom: CGFloat = 1
    private var ghosts: [(trace: Trace, age: Double)] = []
    private var link: CADisplayLink?, clock = 0.0, last = CACurrentMediaTime(), moved: CGFloat = 0

    init() {
        super.init(frame: .zero, device: Lens.shared.device)
        colorPixelFormat = .bgra8Unorm
        isPaused = true
        enableSetNeedsDisplay = false
        framebufferOnly = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("顕微鏡の視野")
    }
    required init(coder: NSCoder) { fatalError() }
    /// 図鑑や計器の下になっているところは、さわれない
    override func hitTest(_ p: NSPoint) -> NSView? { covered || convert(p, from: superview).x > bounds.width - panel ? nil : super.hitTest(p) }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 画面の書きかえに、ぴったり合わせて描く
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        let l = displayLink(target: self, selector: #selector(refresh))
        l.add(to: .main, forMode: .common)
        link = l
    }
    @objc private func refresh() {
        guard let store, let w = window, w.occlusionState.contains(.visible) else { return }
        ahead = store.advance()
        draw()
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if bounds.width > panel { clamp() }; DispatchQueue.main.async { [weak self] in self?.store?.lensMoved() } }

    /// 視野ぜんたいが、計器のないところにちょうど入る大きさ
    private var fit: CGFloat { let w = (bounds.width - panel) / Ocean.width, h = bounds.height / Ocean.height; return max(0.1, fill ? max(w, h) : min(w, h)) }
    /// ぜんたいが見えるまで引ける
    private var widest: CGFloat { fill ? min((bounds.width - panel) / Ocean.width, bounds.height / Ocean.height) / fit : 1 }
    var scale: CGFloat { fit * zoom }
    var magnification: Int { Int((400 * Double(zoom) / 10).rounded()) * 10 }
    private var middle: CGPoint { CGPoint(x: (bounds.width - panel) / 2, y: bounds.height / 2) }
    private func world(_ p: CGPoint) -> CGPoint { CGPoint(x: center.x + (p.x - middle.x) / scale, y: center.y + (p.y - middle.y) / scale) }

    private func clamp() {
        let w = (bounds.width - panel) / scale / 2, h = bounds.height / scale / 2
        center.x = w * 2 >= Ocean.width ? Ocean.width / 2 : min(Ocean.width - w, max(w, center.x))
        center.y = h * 2 >= Ocean.height ? Ocean.height / 2 : min(Ocean.height - h, max(h, center.y))
    }
    func zoom(by k: CGFloat, at p: CGPoint? = nil) {
        let p = p ?? middle, before = world(p)
        zoom = min(9, max(widest, zoom * k))
        let after = world(p)
        center.x += before.x - after.x; center.y += before.y - after.y
        clamp()
        store?.lensMoved()
    }
    func resetZoom() { zoom = 1; clamp(); store?.lensMoved() }
    func look(at c: Cell, zoom z: CGFloat) { zoom = max(zoom, z); center = CGPoint(x: c.x, y: c.y); clamp(); store?.lensMoved() }
    func forget() { ghosts = [] }

    /// 前のこまから今のこままでの、どのあたりを見せるか（0〜1）
    private var ahead = 1.0
    /// かならず draw() から呼ばれるようにする。ほかから描くと currentDrawable が次の1枚に替わらず、画面が止まって見える
    override func draw(_ dirtyRect: NSRect) {
        guard let store, bounds.width > 1, let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buf = Lens.shared.queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        advance(store, now)
        let px = drawableSize.width / bounds.width
        let (u, list, crumbs) = scene(store, ahead: ahead, middle: CGPoint(x: bounds.width / 2 - middle.x, y: 0), size: bounds.size, pixels: px, mark: true)
        guard let enc = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        Lens.shared.encode(enc, u, cells: list, crumbs: crumbs, water: true)
        enc.endEncoding()
        buf.present(drawable)
        buf.commit()
    }

    private func advance(_ store: OceanStore, _ now: Double) {
        let o = store.ocean, dt = min(0.1, now - last)
        last = now
        if store.running { clock += dt }
        ghosts += o.traces.map { ($0, 0) }
        o.traces = []
        for i in ghosts.indices where store.running { ghosts[i].age += dt }
        ghosts.removeAll { $0.age > ($0.trace.eaten ? 0.5 : 2.2) }
        if ghosts.count > 160 { ghosts.removeFirst(ghosts.count - 160) }
        if let c = store.selected, zoom > 1.2 { center.x += (c.x - center.x) * min(1, 4 * dt); center.y += (c.y - center.y) * min(1, 4 * dt); clamp() }
    }

    /// いま見えているものを、描くための形にそろえる
    private func scene(_ store: OceanStore, ahead: Double, middle: CGPoint, size: CGSize, pixels: CGFloat, mark: Bool) -> (Lens.Uniforms, [Lens.Inst], [SIMD4<Float>]) {
        let o = store.ocean

        func seed(_ id: Int) -> Double { Double((id &* 2654435761) & 0xFFFF) / 65536 }
        var list: [Lens.Inst] = []
        list.reserveCapacity(o.cells.count + ghosts.count)
        for (t, age) in ghosts {
            let c = t.cell, k = age / (t.eaten ? 0.5 : 2.2)
            list.append(Lens.instance(c.genome, x: c.x, y: c.y, heading: c.heading, radius: c.radius * (t.eaten ? 1 - 0.7 * k : 1 + 0.25 * k), stroke: c.stroke, ripe: 0, alpha: 0.9 * (1 - k), seed: seed(c.id), melt: t.eaten ? 0 : k))
        }
        let sizes = o.cells.map(\.radius), last = SIMD4<Double>(repeating: 1 - ahead)
        for i in sizes.indices.sorted(by: { sizes[$0] < sizes[$1] }) {
            let c = o.cells[i], here = SIMD4<Double>(c.x, c.y, c.heading, c.stroke)
            // 記録から読んだばかりのものと、流れなどで大きく動いたものは、そのままの場所に
            let at = c.before == .zero || abs(c.before.x - c.x) + abs(c.before.y - c.y) > 40 ? here : here + (c.before - here) * last
            let grown = 0.72 + 0.28 * min(1, c.age / 5)
            list.append(Lens.instance(c.genome, x: at.x, y: at.y, heading: abs(c.before.z - c.heading) > 1 ? c.heading : at.z, radius: c.radius * grown, stroke: at.w, ripe: c.ripe,
                                      alpha: 0.55 + 0.45 * min(1, c.energy / c.capacity * 2.2), seed: seed(c.id), sick: c.sick > 0 ? 1 : 0, fed: c.role == .hunter ? min(1, c.digest / 5) : 0, mark: mark && c.id == store.selectedID))
        }
        let crumbs = o.crumbs.map { SIMD4<Float>(Float($0.x), Float($0.y), Float(3.4 + $0.worth * 0.9), Float(0.75 + 0.25 * sin($0.phase * 1.3))) }

        let s = scale
        var u = Lens.Uniforms()
        u.cam = [Float(center.x + middle.x / s), Float(center.y), Float(2 * s / size.width), Float(2 * s / size.height)]
        let e = o.event
        func f(_ k: Upheaval) -> Float { e?.kind == k ? Float(e!.force) : 0 }
        u.misc = [Float(clock.truncatingRemainder(dividingBy: 3600)), Float(s * pixels), Float(min(1.8, o.brightness)), f(.eruption)]
        let b = o.beams().map { SIMD4<Float>(Float($0.x), Float($0.y), Float($0.r), 0) }
        u.beams = (b[0], b[1], b[2])
        if let e, e.kind == .impact { u.hit = [Float(e.x), Float(e.y), Float(max(0.001, e.age)), 0] }
        u.hit.w = f(.freeze)
        u.more = [Float(size.width), Float(size.height), f(.suffocate), 0]
        u.vent = [Float(Ocean.vent.x), Float(Ocean.vent.y), store.electron ? 1 : 0, Float((Int(clock * 12) % 512))]
        return (u, list, crumbs)
    }

    /// いまの視野を、計器をのぞいて写真に撮る
    func shoot() -> CGImage? {
        guard let store, bounds.width > panel + 50 else { return nil }
        let size = CGSize(width: bounds.width - panel, height: bounds.height), k = max(2, 2400 / size.width)
        let (u, list, crumbs) = scene(store, ahead: 1, middle: .zero, size: size, pixels: k, mark: false)
        return Lens.shared.develop(u, cells: list, crumbs: crumbs, water: true, width: Int(size.width * k), height: Int(size.height * k))
    }

    // MARK: さわる

    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); moved = 0 }
    override func mouseDragged(with e: NSEvent) {
        moved += abs(e.deltaX) + abs(e.deltaY)
        guard moved > 4, zoom > 1 || fill else { return }
        center.x -= e.deltaX / scale; center.y += e.deltaY / scale
        clamp()
    }
    override func mouseUp(with e: NSEvent) {
        guard moved <= 4, let store else { return }
        let p = world(at(e))
        let hit = store.ocean.cells.map { ($0.id, hypot($0.x - p.x, $0.y - p.y) - $0.radius) }.min { $0.1 < $1.1 }
        if let hit, hit.1 < 7 / scale { store.select(hit.0) }
        else if store.selectedID != nil { store.select(nil) }
        else if p.x > 0, p.y > 0, p.x < Ocean.width, p.y < Ocean.height { store.ocean.feed(x: p.x, y: p.y) }
    }
    override func scrollWheel(with e: NSEvent) {
        if e.hasPreciseScrollingDeltas, !e.modifierFlags.contains(.command) {
            center.x -= e.scrollingDeltaX / scale; center.y += e.scrollingDeltaY / scale
            clamp()
        } else { zoom(by: exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.08)), at: at(e)) }
    }
    override func magnify(with e: NSEvent) { zoom(by: 1 + e.magnification, at: at(e)) }
}

struct Microscope: NSViewRepresentable {
    let store: OceanStore, panel: CGFloat, fill: Bool, covered: Bool
    func makeNSView(context: Context) -> MicroscopeView {
        let v = MicroscopeView()
        v.store = store; v.panel = panel
        store.view = v
        return v
    }
    func updateNSView(_ v: MicroscopeView, context: Context) { v.panel = panel; v.fill = fill; v.covered = covered }
}
