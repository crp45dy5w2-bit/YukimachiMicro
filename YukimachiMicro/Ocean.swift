import Foundation

struct Cell: Codable, Identifiable {
    let id: Int
    var genome: Genome
    var species: Int
    var generation: Int
    var x: Double, y: Double, heading: Double
    var speed = 0.0
    var energy: Double
    var age = 0.0
    var digest = 0.0
    var sick = 0.0        // 感染してからの残り時間。負は免疫
    var stroke = 0.0      // べん毛の動きの位相
    // 考えていること（保存しなくても困らないが、小さいので一緒に）
    var think = 0.0, aim = 0.0, effort = 0.3
    var children = 0, eaten = 0
    // 遺伝子から決まる値の控え
    var radius: Double, mass: Double, role: Role
    // ひとつ前のこまの場所（なめらかに見せるため）と、計算の控え。どちらも保存しない
    var before = SIMD4<Double>.zero, upkeep = 0.0, leafArea = 0.0
    enum CodingKeys: String, CodingKey { case id, genome, species, generation, x, y, heading, speed, energy, age, digest, sick, stroke, think, aim, effort, children, eaten, radius, mass, role }

    init(id: Int, genome g: Genome, species: Int, generation: Int, x: Double, y: Double, heading: Double, energy: Double) {
        self.id = id; genome = g; self.species = species; self.generation = generation
        self.x = x; self.y = y; self.heading = heading; self.energy = energy
        aim = heading; radius = g.radius; mass = g.mass; role = g.role
        before = [x, y, heading, 0]
    }
    var capacity: Double { 12 * mass }
    /// 分裂のちかさ。0〜1
    var ripe: Double { max(0, min(1, (energy / capacity - 0.78) / 0.17)) }
}

struct Species: Codable, Identifiable {
    let id: Int
    var genus: String, epithet: String
    let parent: Int?
    let genome: Genome
    let born: Double
    var gone: Double?
    var peak = 0, total = 0
    var known: Bool
    var name: String { "\(genus) \(epithet)" }
}

struct News: Codable, Identifiable {
    enum Sort: Int, Codable { case born, gone, event, end }
    let id: Int, sort: Sort, text: String, species: Int?, time: Double
}

/// 食べられるつぶ（マリンスノー）
struct Crumb: Codable { var x: Double, y: Double, worth: Double, phase: Double }

/// 海をゆさぶるできごと
enum Upheaval: Int, CaseIterable, Codable {
    case freeze, eruption, darkness, plague, impact, suffocate, current, bloom
    var name: String { ["大寒波", "熱水噴火", "氷の封鎖", "感染症", "いん石", "酸欠", "乱流", "栄養の大発生"][rawValue] }
    var note: String {
        ["水温が一気に下がる", "熱水がふき出し、水温が上がる", "氷がとじて、光がとどかなくなる", "いちばん多い種に、病気が広がる", "氷をつらぬき、まわりを吹き飛ばす", "大きな体ほど、息ができなくなる", "強い流れが、すみかをかきまぜる", "栄養が雪のようにふる"][rawValue]
    }
    var icon: String { ["snowflake", "flame", "moon.fill", "allergens", "burst.fill", "bubbles.and.sparkles", "tornado", "leaf.fill"][rawValue] }
    var length: Double { [55, 45, 55, 60, 30, 45, 35, 45][rawValue] }
}
struct Event: Codable {
    let kind: Upheaval
    var age = 0.0, before: Int, x: Double, y: Double, target: Int?, fallen = 0
    /// 強さ。ゆっくり始まり、ゆっくりおさまる
    var force: Double { let k = min(1, age / 5) * min(1, (kind.length - age) / 8); return max(0, k) }
}

/// 歴史の1こま。種ごとの数
struct Moment: Codable { let time: Double; let counts: [Int: Int]; let roles: [Int]; let temperature: Double }

/// 食べられた・死んだ場所（絵のためだけ。保存しない）
struct Trace { let cell: Cell, eaten: Bool }

/// ます目ごとの名簿。1こまごとに作りなおすので、つながりの番号だけで持つ
struct Grid {
    var head: [Int32], next: [Int32]
    init(_ boxes: Int, _ count: Int) { head = Array(repeating: -1, count: boxes); next = Array(repeating: -1, count: count) }
    mutating func put(_ i: Int, _ s: Int) { next[i] = head[s]; head[s] = Int32(i) }
}

/// 氷の下の海。画面のことは何も知らない
final class Ocean: Codable {
    static let width = 1200.0, height = 760.0, dt = 1.0 / 30, limit = 210
    private static let gx = 24, gy = 16, box = 50.0
    static let vent = (x: 190.0, y: 120.0)   // 熱水の出る場所（下が 0）

    private(set) var time = 0.0
    private(set) var cells: [Cell] = []
    private(set) var crumbs: [Crumb] = []
    private(set) var species: [Species] = []
    private(set) var news: [News] = []
    private(set) var history: [Moment] = []
    private(set) var event: Event?
    private(set) var generation = 1
    // 実験で変えられる条件
    var temperature = -1.0, light = 1.0, nutrients = 1.0, mutation = 1.0, upheavals = true

    private var dice: Dice
    private var nextID = 1, hunterWait = 200.0, eventWait = 170.0, sampleWait = 0.0, sampleGap = 4.0, crumbDebt = 0.0, spores: [Genome] = []
    private var lastKinds: [Upheaval] = []

    var traces: [Trace] = []

    enum CodingKeys: String, CodingKey {
        case time, cells, crumbs, species, news, history, event, generation, temperature, light, nutrients, mutation, upheavals
        case dice, nextID, hunterWait, eventWait, sampleWait, sampleGap, crumbDebt, spores, lastKinds
    }

    init(seed: UInt64) {
        dice = Dice(state: seed)
        species = [Species(id: 0, genus: Self.genera[Int(seed % UInt64(Self.genera.count))], epithet: "prima", parent: nil, genome: .first, born: 0, known: true)]
        for _ in 0..<46 { add(Genome.first.child(&dice, rate: 1), species: 0, generation: 1, x: dice.range(200, 1000), y: dice.range(150, 650), share: dice.range(0.4, 0.75)) }
        for _ in 0..<110 { drop() }
        sample()
    }

    private func id() -> Int { nextID += 1; return nextID }
    private func add(_ g: Genome, species s: Int, generation n: Int, x: Double, y: Double, share: Double) {
        cells.append(Cell(id: id(), genome: g, species: s, generation: n, x: x, y: y, heading: dice.range(-.pi, .pi), energy: 12 * g.mass * share))
        species[s].total += 1
    }
    private func drop(_ x: Double? = nil, _ y: Double? = nil, worth: Double = 2.4) {
        // 熱水のまわりは栄養が多い
        let near = dice.unit() < 0.22
        crumbs.append(Crumb(x: x ?? (near ? Self.vent.x + dice.gauss() * 130 : dice.range(10, Self.width - 10)), y: y ?? (near ? Self.vent.y + dice.gauss() * 100 : dice.range(10, Self.height - 10)), worth: worth, phase: dice.range(0, 6.28)))
        crumbs[crumbs.count - 1].x = min(Self.width - 5, max(5, crumbs[crumbs.count - 1].x))
        crumbs[crumbs.count - 1].y = min(Self.height - 5, max(5, crumbs[crumbs.count - 1].y))
    }

    // MARK: 環境

    /// 氷の割れ目からさす光。ゆっくり動く
    func beams() -> [(x: Double, y: Double, r: Double)] {
        (0..<3).map { i in
            let k = Double(i)
            return (Self.width * (0.24 + 0.27 * k) + sin(time * 0.011 + k * 2.1) * 120, Self.height * (0.66 - 0.17 * k * (2 - k)) + cos(time * 0.009 + k * 1.7) * 90, 175 - 18 * k)
        }
    }
    private func force(_ k: Upheaval) -> Double { event?.kind == k ? event!.force : 0 }
    var brightness: Double { light * (1 - 0.93 * force(.darkness)) * (1 - 0.7 * force(.impact)) }
    var water: Double { temperature - 7.5 * force(.freeze) + 6 * force(.eruption) }
    private func warmth(_ x: Double, _ y: Double) -> Double {
        let d = ((x - Self.vent.x) * (x - Self.vent.x) + (y - Self.vent.y) * (y - Self.vent.y)) / (250 * 250)
        return d > 6 ? 0 : 8 * exp(-d)
    }
    func heat(x: Double, y: Double) -> Double { water + warmth(x, y) * (1 + force(.eruption)) }

    // MARK: 1こま

    func step() {
        let dt = Self.dt
        time += dt
        let beams = beams(), bright = brightness, water = water, erupt = force(.eruption), choke = force(.suffocate), flow = force(.current)
        func sun(_ x: Double, _ y: Double) -> Double {
            var l = 0.22
            for b in beams { let d = ((x - b.x) * (x - b.x) + (y - b.y) * (y - b.y)) / (b.r * b.r); if d < 6 { l += exp(-d) } }
            return l * bright
        }
        // ます目ごとに、いる生物・つぶ・光の取り合い
        let n = Self.gx * Self.gy
        var who = Grid(n, cells.count), food = Grid(n, crumbs.count), shade = [Double](repeating: 0, count: n)
        func slot(_ x: Double, _ y: Double) -> Int { min(Self.gy - 1, max(0, Int(y / Self.box))) * Self.gx + min(Self.gx - 1, max(0, Int(x / Self.box))) }
        for i in cells.indices {
            let s = slot(cells[i].x, cells[i].y)
            shade[s] += Double(cells[i].genome.v[4]) * cells[i].mass
        }
        // うしろから入れると、番号の小さい順にたどれる
        for i in cells.indices.reversed() { who.put(i, slot(cells[i].x, cells[i].y)) }
        for i in crumbs.indices.reversed() { food.put(i, slot(crumbs[i].x, crumbs[i].y)) }
        var gone = [Bool](repeating: false, count: crumbs.count), dead = [UInt8](repeating: 0, count: cells.count)

        func around(_ x: Double, _ y: Double, _ r: Double, _ list: Grid, _ f: (Int) -> Void) {
            let x0 = max(0, Int((x - r) / Self.box)), x1 = min(Self.gx - 1, Int((x + r) / Self.box)), y0 = max(0, Int((y - r) / Self.box)), y1 = min(Self.gy - 1, Int((y + r) / Self.box))
            guard x0 <= x1, y0 <= y1 else { return }
            for j in y0...y1 { for i in x0...x1 { var k = list.head[j * Self.gx + i]; while k >= 0 { f(Int(k)); k = list.next[Int(k)] } } }
        }

        // 獲物が少ないほど、うまく隠れて見つからない。捕食者が多すぎると、なわばりが足りなくなる
        let hunters = cells.reduce(0) { $0 + ($1.role == .hunter ? 1 : 0) }, prey = Double(cells.count - hunters)
        let catchable = prey * prey / (prey * prey + 70 * 70), crowd = Double(hunters) / max(1, prey) * 6
        for i in cells.indices where dead[i] == 0 {
            var c = cells[i]
            let g = c.genome
            c.before = [c.x, c.y, c.heading, c.stroke]
            if c.upkeep == 0 { c.upkeep = 0.022 + 0.135 * pow(c.mass, 0.66); c.leafArea = pow(c.mass, 0.70) }
            c.age += dt
            c.digest = max(0, c.digest - dt)
            c.think -= dt
            // 考える
            if c.think <= 0 {
                c.think = 0.22 + dice.unit() * 0.16
                let see = c.radius + 34 + 150 * g[.sense]
                var danger = 1e9, dx = 0.0, dy = 0.0, best = 1e9, tx = 0.0, ty = 0.0, found = false
                let hungry = c.energy < c.capacity * 0.97 && c.digest <= 0
                around(c.x, c.y, see, who) { k in
                    guard k != i, dead[k] == 0 else { return }
                    let o = cells[k], ox = o.x - c.x, oy = o.y - c.y, d = (ox * ox + oy * oy).squareRoot()
                    guard d < see else { return }
                    if o.role == .hunter, d < danger, Self.edible(c, by: o), o.species != c.species { danger = d; dx = ox; dy = oy }
                    if c.role == .hunter, hungry, d < best, Self.edible(o, by: c), o.species != c.species, g.distance(o.genome) > 0.3 { best = d; tx = ox; ty = oy; found = true }
                }
                if danger < 26 + c.radius + 85 * g[.sense] {
                    c.aim = atan2(-dy, -dx) + dice.range(-0.3, 0.3); c.effort = 1
                } else if found {
                    c.aim = atan2(ty, tx); c.effort = best < 110 ? 1.3 : 0.6
                } else {
                    if c.role != .hunter || c.energy < c.capacity * 0.55 {
                        let want = 1 - 0.55 * g[.pigment]
                        around(c.x, c.y, see, food) { k in
                            guard !gone[k] else { return }
                            let ox = crumbs[k].x - c.x, oy = crumbs[k].y - c.y, d = (ox * ox + oy * oy).squareRoot() / want
                            if d < best, d < see { best = d; tx = ox; ty = oy; found = true }
                        }
                    }
                    if found { c.aim = atan2(ty, tx); c.effort = 0.5 }
                    else {
                        // 光と、合う水温のほうへ。何もなければただよう
                        func good(_ a: Double) -> Double {
                            let x = c.x + cos(a) * 60, y = c.y + sin(a) * 60
                            guard x > 0, y > 0, x < Self.width, y < Self.height else { return -9 }
                            let m = (heat(x: x, y: y) - g.preferred) / 6
                            return g[.pigment] * sun(x, y) * 1.2 / (1 + shade[slot(x, y)] * 0.12) - 0.55 * m * m
                        }
                        let a = c.heading + dice.range(-0.5, 0.5), l = good(a - 0.8), m = good(a), r = good(a + 0.8)
                        c.aim = l > m && l > r ? a - 0.8 : r > m ? a + 0.8 : a
                        c.effort = c.role == .hunter ? 0.45 : 0.22
                    }
                }
            }
            // 泳ぐ
            var turn = (c.aim - c.heading).truncatingRemainder(dividingBy: 2 * .pi)
            if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
            let agile = (1.3 + 4.2 * g[.cilia]) / (0.6 + 0.4 * c.radius / 15)
            c.heading += max(-agile * dt, min(agile * dt, turn))
            c.speed += (g.topSpeed * c.effort - c.speed) * min(1, 2.6 * dt)
            c.stroke += dt * (2 + 0.16 * c.speed)
            c.x += (cos(c.heading) * c.speed + (flow > 0 ? flow * 95 * sin(c.y / 90 + time * 0.5) : 0)) * dt
            c.y += (sin(c.heading) * c.speed + (flow > 0 ? flow * 80 * cos(c.x / 110 - time * 0.4) : 0)) * dt
            let e = c.radius
            if c.x < e { c.x = e; c.aim = dice.range(-1, 1); c.think = 1 } else if c.x > Self.width - e { c.x = Self.width - e; c.aim = .pi + dice.range(-1, 1); c.think = 1 }
            if c.y < e { c.y = e; c.aim = .pi / 2 + dice.range(-1, 1); c.think = 1 } else if c.y > Self.height - e { c.y = Self.height - e; c.aim = -.pi / 2 + dice.range(-1, 1); c.think = 1 }

            // 使うエネルギー
            let here = water + warmth(c.x, c.y) * (1 + erupt), gap = (here - g.preferred) / 5.5, m = c.mass
            // 部品をいくつも持つほど、急に高くつく。だから、どれかに特化したほうが得になる
            let parts = 0.9 * g[.flagella] + 0.8 * g[.cilia] + 0.95 * g[.spine] + 0.7 * g[.sense] + 0.6 * g[.jaw] + 0.75 * g[.pigment]
            var cost = c.upkeep * (0.95 + 0.27 * parts * parts)
            cost *= 1 + min(9, gap * gap * 0.75)
            cost += 0.30 * g[.flagella] * c.effort * c.effort * m.squareRoot() + 0.05 * g[.cilia] * c.effort
            if c.role == .hunter { cost *= 0.8 + 0.25 * min(6, crowd * crowd) }
            if choke > 0 { cost += choke * 0.55 * pow(m, 1.35) }
            // 光合成。同じ場所にいるほど、光を分け合う
            let mouth = g[.jaw], leaf = g[.pigment] * (1 - 0.75 * mouth)
            var gain = 0.82 * leaf * sun(c.x, c.y) * c.leafArea / (1 + shade[slot(c.x, c.y)] * 1.1)
            // つぶを食べる
            if c.energy < c.capacity {
                let reach = c.radius + 3 + 13 * g[.cilia]
                around(c.x, c.y, reach, food) { k in
                    guard !gone[k] else { return }
                    let ox = crumbs[k].x - c.x, oy = crumbs[k].y - c.y
                    if ox * ox + oy * oy < reach * reach { gone[k] = true; gain += crumbs[k].worth * (1 - 0.75 * mouth) * (1 - 0.55 * g[.pigment]) / dt }
                }
            }
            // おそう
            if c.role == .hunter, c.digest <= 0, c.energy < c.capacity * 0.97 {
                around(c.x, c.y, c.radius + 28, who) { k in
                    guard c.digest <= 0, k != i, dead[k] == 0 else { return }
                    let o = cells[k], d = ((o.x - c.x) * (o.x - c.x) + (o.y - c.y) * (o.y - c.y)).squareRoot()
                    guard d < c.radius + o.radius * 0.5, o.species != c.species, Self.edible(o, by: c), g.distance(o.genome) > 0.3 else { return }
                    guard dice.unit() < catchable else { c.digest = 1.5; c.think = 0; return }
                    dead[k] = 2
                    c.eaten += 1
                    c.digest = 4 + 5 * o.mass / c.mass
                    gain += 0.78 * (o.energy + 4.5 * o.mass) * (0.45 + 0.55 * mouth) / dt
                }
            }
            // 病気
            if c.sick > 0 {
                cost += 1.1 * m
                c.sick -= dt
                if c.sick <= 0 { c.sick = -120 }
                if dice.unit() < dt * 1.3 { around(c.x, c.y, 60, who) { k in
                    if k != i, dead[k] == 0, cells[k].sick == 0, cells[k].species == c.species || g.distance(cells[k].genome) < 0.22,
                       pow(cells[k].x - c.x, 2) + pow(cells[k].y - c.y, 2) < 3600, dice.unit() < 0.35 { cells[k].sick = 11 }
                } }
            } else if c.sick < 0 { c.sick = min(0, c.sick + dt) }

            c.energy = min(c.capacity, c.energy + (gain - cost) * dt)
            if c.energy <= 0 || dice.unit() < dt * (0.0022 + 0.0001 * max(0, Double(c.children) - 2)) { dead[i] = 1 }
            cells[i] = c
        }

        // 体どうしは、やわらかく押しあって、少し間をあける
        var body = cells.map { SIMD4<Double>($0.x, $0.y, $0.radius, $0.mass) }
        for i in body.indices where dead[i] == 0 {
            let a = body[i]
            var px = 0.0, py = 0.0
            around(a.x, a.y, a.z + 40, who) { k in
                let b = body[k], dx = a.x - b.x, dy = a.y - b.y, reach = (a.z + b.z) * 1.4, dd = dx * dx + dy * dy
                guard dd < reach * reach, k != i, dead[k] == 0 else { return }
                let d = max(0.5, dd.squareRoot()), f = (reach - d) * 2.4 * dt * b.w / (a.w + b.w)
                px += dx / d * f; py += dy / d * f
            }
            body[i].x = min(Self.width - a.z, max(a.z, a.x + px)); body[i].y = min(Self.height - a.z, max(a.z, a.y + py))
            cells[i].x = body[i].x; cells[i].y = body[i].y
        }

        if var e = event {
            e.age += dt
            if e.kind == .impact, e.age >= 3, e.age - dt < 3 {
                for i in cells.indices where dead[i] == 0 {
                    let d = hypot(cells[i].x - e.x, cells[i].y - e.y)
                    if d < 235 { dead[i] = 1 } else if d < 420 { cells[i].heading = atan2(cells[i].y - e.y, cells[i].x - e.x); cells[i].speed = 260 * (1 - (d - 235) / 260) }
                }
            }
            if e.kind == .plague, e.age - dt == 0, let t = e.target {
                var k = 0
                for i in cells.indices where cells[i].species == t && dead[i] == 0 && k < 6 { cells[i].sick = 11; k += 1 }
            }
            e.fallen += dead.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
            event = e
            if e.age >= e.kind.length {
                event = nil
                let now = cells.count - dead.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
                post(.end, e.kind == .bloom ? "栄養の大発生がおさまった（\(e.before) → \(now)個体）" : "\(e.kind.name)がおさまった。\(e.fallen)個体が死に、\(now)個体が残った", nil)
            }
        }

        // 分裂
        let count = cells.count
        for i in 0..<count where dead[i] == 0 && cells[i].energy >= cells[i].capacity * 0.95 && cells[i].age > 7 && cells.count < Self.limit && cells[i].sick <= 0 {
            let p = cells[i], g = p.genome.child(&dice, rate: mutation), a = p.heading
            var c = Cell(id: id(), genome: g, species: place(g, from: p.species), generation: p.generation + 1,
                         x: p.x - cos(a) * p.radius * 0.8, y: p.y - sin(a) * p.radius * 0.8, heading: a + .pi + dice.range(-0.4, 0.4), energy: min(p.energy * 0.46, g.mass * 7))
            c.stroke = dice.range(0, 6)
            species[c.species].total += 1
            cells.append(c)
            cells[i].x += cos(a) * p.radius * 0.6
            cells[i].y += sin(a) * p.radius * 0.6
            cells[i].energy = p.energy * 0.46
            cells[i].age = 0
            cells[i].children += 1
            generation = max(generation, c.generation)
        }
        // 死んだものは、つぶにもどる
        if dead.contains(where: { $0 > 0 }) {
            for i in 0..<count where dead[i] > 0 {
                if traces.count < 200 { traces.append(Trace(cell: cells[i], eaten: dead[i] == 2)) }
                if dead[i] == 1 { for _ in 0..<min(4, 1 + Int(cells[i].mass)) where crumbs.count < 420 { drop(cells[i].x + dice.gauss() * 12, cells[i].y + dice.gauss() * 12, worth: 1.5); gone.append(false) } }
            }
            var k = 0
            cells.removeAll { _ in defer { k += 1 }; return k < count && dead[k] > 0 }
        }
        if gone.contains(true) { var k = 0; crumbs.removeAll { _ in defer { k += 1 }; return gone[k] } }

        // マリンスノー
        crumbDebt += dt * 12 * nutrients * (1 + 4 * force(.bloom))
        while crumbDebt >= 1 { crumbDebt -= 1; if crumbs.count < 420 { drop() } }
        for i in crumbs.indices {
            crumbs[i].phase += dt
            crumbs[i].x = min(Self.width - 3, max(3, crumbs[i].x + (sin(crumbs[i].phase * 0.6) * 2.5 + flow * 95 * sin(crumbs[i].y / 90 + time * 0.5)) * dt))
            crumbs[i].y = min(Self.height - 3, max(3, crumbs[i].y + (-1.6 + flow * 80 * cos(crumbs[i].x / 110 - time * 0.4)) * dt))
        }

        // 底に着いたつぶは、沈んで見えなくなる
        crumbs.removeAll { $0.y <= 3.5 }

        sampleWait -= dt
        if sampleWait <= 0 { sampleWait += sampleGap; census(); sample() }
        if event == nil, upheavals {
            eventWait -= dt
            if eventWait <= 0 {
                let kinds = Upheaval.allCases.filter { !lastKinds.contains($0) }
                begin(kinds[Int(dice.next() % UInt64(kinds.count))])
            }
        }
    }

    /// 口が大きく体も大きいほど食べられる。とげは食べられにくい
    static func edible(_ prey: Cell, by h: Cell) -> Bool {
        h.genome[.jaw] * h.radius / prey.radius > 0.24 + 0.80 * prey.genome[.spine]
    }

    func begin(_ k: Upheaval) {
        guard event == nil else { return }
        eventWait = dice.range(170, 260)
        lastKinds = Array((lastKinds + [k]).suffix(4))
        var n = [Int: Int]()
        for c in cells { n[c.species, default: 0] += 1 }
        event = Event(kind: k, before: cells.count, x: dice.range(300, Self.width - 300), y: dice.range(220, Self.height - 220), target: n.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key)
        post(.event, "\(k.name)：\(k.note)", nil)
    }
    func feed(x: Double, y: Double) {
        for _ in 0..<14 where crumbs.count < 480 { drop(x + dice.gauss() * 26, y + dice.gauss() * 26) }
    }

    // MARK: 種

    static let split = 0.34, quorum = 5

    private func place(_ g: Genome, from parent: Int) -> Int {
        guard g.distance(species[parent].genome) > Self.split else { return parent }
        // すでに近い種がいれば、そこへ入る
        let near = Set(cells.lazy.map(\.species)).map { ($0, g.distance(species[$0].genome)) }.min { ($0.1, $0.0) < ($1.1, $1.0) }
        if let near, near.1 < Self.split * 0.8 { return near.0 }
        species.append(Species(id: species.count, genus: "", epithet: "", parent: parent, genome: g, born: time, known: false))
        return species.count - 1
    }
    /// まだ名のない種は、名のある先祖にふくめて数える
    func knownSpecies(_ id: Int) -> Int {
        var s = species[id]
        while !s.known, let p = s.parent { s = species[p] }
        return s.id
    }
    private func census() {
        var n = [Int: Int]()
        for c in cells { n[c.species, default: 0] += 1 }
        for (id, k) in n.sorted(by: { $0.key < $1.key }) where k > species[id].peak {
            species[id].peak = k
            if !species[id].known, k >= Self.quorum {
                species[id].known = true
                baptize(id)
                post(.born, "新種　\(species[id].name)", id)
            }
        }
        for id in species.indices where species[id].gone == nil && n[id] == nil {
            species[id].gone = time
            if species[id].known { post(.gone, "絶滅　\(species[id].name)", id) }
        }
        if cells.count >= 40, let g = cells.randomElement(using: &dice)?.genome { spores = Array((spores + [g]).suffix(30)) }
        // 捕食者が長くいないと、生き残りの中から新しい捕食者があらわれる
        if cells.contains(where: { $0.role == .hunter }) { hunterWait = 100 } else { hunterWait -= sampleGap }
        if hunterWait <= 0, cells.count > 70, let p = cells.filter({ $0.role == .grazer }).randomElement(using: &dice) ?? cells.randomElement(using: &dice) {
            hunterWait = 100
            var g = p.genome
            g[.jaw] = 0.55; g[.pigment] = 0.04; g[.size] = max(0.5, g[.size] + 0.2); g[.flagella] = max(0.5, g[.flagella]); g[.sense] = max(0.5, g[.sense]); g[.spine] = 0.05
            for _ in 0..<4 { let h = g.child(&dice, rate: 1); add(h, species: place(h, from: p.species), generation: p.generation + 1, x: p.x + dice.gauss() * 40, y: p.y + dice.gauss() * 40, share: 0.7) }
            post(.event, "口の大きな変異体があらわれた", nil)
        }
        // ほとんどいなくなったら、氷の中で眠っていた胞子が目をさます
        if cells.count < 14, !spores.isEmpty {
            for _ in 0..<16 {
                let g = spores[Int(dice.next() % UInt64(spores.count))]
                var best = (0, 1e9)
                for s in species where s.known { let d = g.distance(s.genome); if d < best.1 { best = (s.id, d) } }
                species[best.0].gone = nil
                add(g, species: best.0, generation: generation, x: dice.range(100, Self.width - 100), y: dice.range(100, Self.height - 100), share: 0.8)
            }
            post(.event, "氷の中の胞子が目をさました", nil)
        }
    }
    private func sample() {
        var n = [Int: Int](), r = [0, 0, 0]
        for c in cells { n[knownSpecies(c.species), default: 0] += 1; r[c.role.rawValue] += 1 }
        history.append(Moment(time: time, counts: n, roles: r, temperature: water))
        // 長くなったら、間をぬいて全体を残す
        if history.count > 480 {
            history = history.enumerated().compactMap { $0 % 2 == 0 ? $1 : nil }
            sampleGap *= 2
        }
    }
    private func post(_ s: News.Sort, _ t: String, _ id: Int?) {
        news.append(News(id: self.id(), sort: s, text: t, species: id, time: time))
        if news.count > 80 { news.removeFirst(news.count - 80) }
    }

    static let genera = ["Glaciella", "Nivalia", "Cryonema", "Borealis", "Pagomonas", "Hiemella", "Algidium", "Frigoria", "Pruinella", "Chionema", "Gelidium", "Stiriax", "Polaria", "Brumella", "Noctiluca", "Umbrella", "Vitrea", "Lumenia", "Abyssia", "Thalassia", "Nebulina", "Arcturia", "Septentria", "Hyalina"]
    private func baptize(_ id: Int) {
        let g = species[id].genome
        var a = species[id].parent
        while let p = a, !species[p].known { a = species[p].parent }
        let up = a.map { species[$0] } ?? species[0]
        // 生き方が変わるほど離れたら、新しい属になる
        var root = up
        while let p = root.parent.map({ species[knownSpecies($0)] }), p.genus == root.genus { root = p }
        let fresh = g.distance(root.genome) > 0.75 || g.role != root.genome.role
        let used = Set(species.lazy.filter { $0.known }.map(\.genus))
        species[id].genus = fresh ? (Self.genera.filter { !used.contains($0) }.randomElement(using: &dice) ?? up.genus) : up.genus
        let names = Set(species.lazy.filter { $0.known && $0.id != id }.map(\.name))
        let order = Gene.allCases.sorted { abs(g[$0] - up.genome[$0]) > abs(g[$1] - up.genome[$1]) }
        for k in order {
            for w in g[k] > up.genome[k] ? k.latin.high : k.latin.low where !names.contains("\(species[id].genus) \(w)") { species[id].epithet = w; return }
        }
        species[id].epithet = "sp. \(id)"
    }
}
