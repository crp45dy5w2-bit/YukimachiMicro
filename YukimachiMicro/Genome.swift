import Foundation

/// 保存できる乱数。同じ種からは、いつも同じ海ができる
struct Dice: RandomNumberGenerator, Codable {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) * 0x1p-53 }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
    mutating func gauss() -> Double { sqrt(-2 * log(max(1e-12, unit()))) * cos(2 * .pi * unit()) }
}

/// 生き方。遺伝子の割合から決まる
enum Role: Int, CaseIterable, Codable {
    case producer, grazer, hunter
    var name: String { ["光合成", "濾過食", "捕食"][rawValue] }
}

/// 親から子へ伝わる性質。どれも 0〜1
enum Gene: Int, CaseIterable, Codable {
    case size, flagella, cilia, spine, pigment, jaw, sense, warm, lobe, hue

    /// 計器に出すもの（形のくびれと色あいは、見た目だけなので出さない）
    static let shown: [Gene] = [.size, .flagella, .cilia, .spine, .pigment, .jaw, .sense, .warm]
    var label: String { ["体格", "べん毛", "せん毛", "とげ", "葉緑体", "口", "眼点", "適温", "くびれ", "色"][rawValue] }
    var note: String {
        switch self {
        case .size: "大きいほど食べられにくいが、多くのエネルギーがいる"
        case .flagella: "速く泳げる。使うほど疲れる"
        case .cilia: "すばやく曲がれて、まわりの栄養をかき集められる"
        case .spine: "食べられにくくなる。作るのにエネルギーがいる"
        case .pigment: "光からエネルギーを作れる"
        case .jaw: "ほかの生物を食べられる。そのぶん光合成は苦手になる"
        case .sense: "遠くの獲物や敵に気づける"
        case .warm: "低いと冷たい水、高いとあたたかい水に強い"
        default: ""
        }
    }
    /// 学名につける言葉（低い側、高い側）
    var latin: (low: [String], high: [String]) {
        switch self {
        case .size: (["minuta", "parva"], ["magna", "gigas"])
        case .flagella: (["lenta", "immota"], ["rapida", "caudata"])
        case .cilia: (["nuda", "glabra"], ["ciliata", "crinita"])
        case .spine: (["mollis", "levis"], ["spinosa", "armata"])
        case .pigment: (["pallida", "hyalina"], ["viridis", "lucifera"])
        case .jaw: (["mitis", "placida"], ["vorax", "ferox"])
        case .sense: (["caeca", "obscura"], ["ocellata", "vigilans"])
        case .warm: (["glacialis", "algida"], ["thermalis", "ignea"])
        case .lobe: (["rotunda", "simplex"], ["lobata", "stellata"])
        case .hue: (["cana", "livida"], ["aurea", "nitida"])
        }
    }
}

struct Genome: Codable, Equatable {
    var v: SIMD16<Float>
    subscript(_ g: Gene) -> Double {
        get { Double(v[g.rawValue]) }
        set { v[g.rawValue] = Float(min(1, max(0, newValue))) }
    }
    static let first: Genome = {
        var g = Genome(v: .zero)
        for (k, x) in [(Gene.size, 0.30), (.flagella, 0.25), (.cilia, 0.28), (.spine, 0.04), (.pigment, 0.38), (.jaw, 0.06), (.sense, 0.25), (.warm, 0.42), (.lobe, 0.12), (.hue, 0.5)] { g[k] = x }
        return g
    }()

    func child(_ dice: inout Dice, rate: Double) -> Genome {
        var g = self
        for k in Gene.allCases {
            // ふだんは少しだけ、まれに大きく変わる
            let big = dice.unit() < 0.02 * rate
            g[k] = g[k] + dice.gauss() * (big ? 0.22 : 0.022 * rate)
        }
        return g
    }
    private static let weight: SIMD16<Float> = [1, 1, 1, 1, 1.2, 1.4, 0.6, 0.8, 0.5, 0.25, 0, 0, 0, 0, 0, 0]
    func distance(_ o: Genome) -> Double {
        let d = (v - o.v) * Self.weight
        return Double((d * d).sum()).squareRoot()
    }

    var role: Role { self[.jaw] > 0.27 && self[.jaw] > self[.pigment] * 0.7 ? .hunter : self[.pigment] > 0.34 ? .producer : .grazer }
    var radius: Double { 7.5 + 21 * pow(self[.size], 1.15) }
    var mass: Double { pow(radius / 15, 2) }
    var preferred: Double { -6 + 16 * self[.warm] }
    var topSpeed: Double { (14 + 92 * self[.flagella] + 16 * self[.cilia]) / (0.92 + 0.20 * radius / 15) }
}
