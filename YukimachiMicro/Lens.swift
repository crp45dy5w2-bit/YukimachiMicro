import AppKit
import MetalKit

/// 顕微鏡のレンズ。遺伝子の数字を、そのまま形にして描く（GPU）
final class Lens {
    static let shared = Lens()
    struct Inst { var place, a, b, c, d, tint: SIMD4<Float> }
    struct Uniforms {
        var cam = SIMD4<Float>.zero          // 中心 x, y と、1 単位の長さ（画面の -1...1 で）
        var misc = SIMD4<Float>.zero         // 時刻, 1 単位のピクセル数, 明るさ, 噴火
        var beams: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero)
        var hit = SIMD4<Float>.zero          // いん石 x, y, 時間, 寒波
        var more = SIMD4<Float>.zero         // 幅, 高さ, 酸欠, 熱水の強さ
        var vent = SIMD4<Float>.zero         // 熱水 x, y, 電顕なら 1, 撮るたびに変わる数
    }

    let device: MTLDevice, queue: MTLCommandQueue
    private let water, cell, crumb: MTLRenderPipelineState
    private var portraits: [String: CGImage] = [:]

    private init() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { fatalError("この Mac では Metal が使えません") }
        device = d; queue = q
        do {
            let lib = try d.makeLibrary(source: Self.source, options: nil)
            func pipe(_ v: String, _ f: String, blend: Bool) throws -> MTLRenderPipelineState {
                let p = MTLRenderPipelineDescriptor()
                p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f)
                let c = p.colorAttachments[0]!
                c.pixelFormat = .bgra8Unorm
                if blend {
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                return try d.makeRenderPipelineState(descriptor: p)
            }
            water = try pipe("full", "waterFrag", blend: false)
            cell = try pipe("cellVert", "cellFrag", blend: true)
            crumb = try pipe("crumbVert", "crumbFrag", blend: true)
        } catch { fatalError("レンズの準備に失敗: \(error)") }
    }

    /// 体の色。光合成は青緑、濾過食は青紫、捕食は朱
    static func tint(_ g: Genome) -> SIMD4<Float> {
        let h = g[.hue]
        let (hue, sat, bri): (Double, Double, Double) = switch g.role {
        case .producer: (0.36 + 0.17 * h, 0.52, 0.93)
        case .grazer: (0.60 + 0.20 * h, 0.40, 1.0)
        case .hunter: ((0.955 + 0.12 * h).truncatingRemainder(dividingBy: 1), 0.62, 1.0)
        }
        func f(_ n: Double) -> Float { let k = (n + hue * 6).truncatingRemainder(dividingBy: 6); return Float(bri * (1 - sat * max(0, min(k, 4 - k, 1)))) }
        return [f(5), f(3), f(1), 1]
    }
    static func instance(_ g: Genome, x: Double, y: Double, heading: Double, radius: Double, stroke: Double, ripe: Double, alpha: Double, seed: Double, sick: Double = 0, fed: Double = 0, mark: Bool = false, melt: Double = 0) -> Inst {
        Inst(place: [Float(x), Float(y), Float(heading), Float(radius)],
             a: [g.v[1], g.v[2], g.v[3], g.v[4]], b: [g.v[5], g.v[6], g.v[8], Float(seed)],
             c: [Float(stroke.truncatingRemainder(dividingBy: 200 * .pi)), Float(ripe), Float(alpha), Float(melt)],
             d: [Float(sick), Float(fed), mark ? 1 : 0, Float(heading)], tint: tint(g))
    }

    func encode(_ e: MTLRenderCommandEncoder, _ u: Uniforms, cells: [Inst], crumbs: [SIMD4<Float>], water w: Bool) {
        var u = u
        e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        if w { e.setRenderPipelineState(water); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        if !crumbs.isEmpty, let b = device.makeBuffer(bytes: crumbs, length: crumbs.count * 16) {
            e.setRenderPipelineState(crumb); e.setVertexBuffer(b, offset: 0, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: crumbs.count)
        }
        if !cells.isEmpty, let b = device.makeBuffer(bytes: cells, length: cells.count * MemoryLayout<Inst>.stride) {
            e.setRenderPipelineState(cell); e.setVertexBuffer(b, offset: 0, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: cells.count)
        }
    }

    /// 画面の外で焼いて、1枚の絵にする
    func develop(_ u: Uniforms, cells: [Inst], crumbs: [SIMD4<Float>], water w: Bool, width: Int, height: Int) -> CGImage? {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        t.usage = [.renderTarget]; t.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let pass = MTLRenderPassDescriptor()
        guard let tex = device.makeTexture(descriptor: t), let buf = queue.makeCommandBuffer() else { return nil }
        pass.colorAttachments[0].texture = tex; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = u.vent.z > 0 ? MTLClearColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1) : MTLClearColor(red: 0.016, green: 0.075, blue: 0.095, alpha: 1)
        guard let e = buf.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(e, u, cells: cells, crumbs: crumbs, water: w)
        e.endEncoding()
        if t.storageMode == .managed, let b = buf.makeBlitCommandEncoder() { b.synchronize(resource: tex); b.endEncoding() }
        buf.commit(); buf.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        tex.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let p = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// 種の標本写真
    func portrait(_ g: Genome, key: String, size: Int = 220, electron: Bool = false) -> CGImage? {
        let key = electron ? key + "e" : key
        if let i = portraits[key] { return i }
        var u = Uniforms()
        u.cam = [0, 0, 1 / 42, 1 / 42]; u.misc = [3, Float(size) / 84, 1, 0]; u.vent.z = electron ? 1 : 0
        let i = develop(u, cells: [Self.instance(g, x: 15 * g[.flagella], y: 10 * g[.flagella], heading: 0.6, radius: 13.5 + 6 * g[.size], stroke: 1.1, ripe: 0, alpha: 1, seed: 0.37)], crumbs: [], water: false, width: size, height: size)
        portraits[key] = i
        return i
    }
    func forget() { portraits = [:] }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4 cam, misc; float4 beams[3]; float4 hit, more, vent; };
    struct I { float4 place, a, b, c, d, tint; };
    static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y); }
    static float fbm(float2 p) { float s = 0, a = .5; for (int i = 0; i < 4; i++) { s += a * noise(p); p = p * 2.03 + 17.1; a *= .5; } return s; }

    // 電子顕微鏡のざらつき。横に走査した、すじも少しまじる
    static float grain(float2 px, float s) { px = floor(px); return (hash(px * .731 + s * 3.17) - .5) * .085 + (hash(float2(px.y * .377, s * 1.7)) - .5) * .026; }

    struct F { float4 pos [[position]]; float2 uv; };
    vertex F full(uint i [[vertex_id]]) { float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1); return { float4(p, 0, 1), p }; }
    fragment float4 waterFrag(F in [[stage_in]], constant U &u [[buffer(0)]]) {
        float2 w = u.cam.xy + in.uv / u.cam.zw; float t = u.misc.x;
        float n = fbm(w / 170 + float2(t * .012, -t * .008)), n2 = fbm(w / 60 + float2(-t * .02, t * .015) + n * 2);
        float l = 0;
        for (int i = 0; i < 3; i++) { float2 d = (w - u.beams[i].xy) / u.beams[i].z; l += exp(-dot(d, d)); }
        l *= u.misc.z;
        float3 c = mix(float3(.006, .035, .052), float3(.012, .075, .095), n);
        c += float3(.075, .330, .340) * l * (.45 + .80 * n2);
        float2 v = (w - u.vent.xy) / float2(260, 220);
        c += float3(.26, .085, .030) * exp(-dot(v, v) * 1.4) * (.30 + .9 * u.misc.w) * (.6 + .7 * n2);
        // 寒波のときは、氷の結晶がひろがる
        if (u.hit.w > 0) { float r = abs(fbm(w / 38) - .5) * 2; c += float3(.16, .25, .32) * u.hit.w * (smoothstep(.10, .0, r) * .8 + .22); }
        if (u.hit.z > 0) { float d = distance(w, u.hit.xy), s = max(0., u.hit.z - 3) * 260, a = u.hit.z < 3 ? 0 : exp(-(u.hit.z - 3) * 1.1);
            c += float3(1, .75, .5) * a * (exp(-pow((d - s) / 26, 2)) * .9 + exp(-d / 110) * .8);
            c += float3(1, .4, .2) * .35 * smoothstep(3., 0., abs(d - 235 * min(1., u.hit.z / 3))) * step(u.hit.z, 3.); }
        c = mix(c, c * float3(1.2, .72, .55) + float3(.045, .018, .008), u.more.z);
        // 観察できる範囲の外は暗く
        float2 o = max(max(-w, w - float2(1200, 760)), 0); c *= .30 + .70 * exp(-length(o) / 45);
        c *= 1 - .38 * smoothstep(.55, 1.5, length(in.uv));
        if (u.vent.z > 0) {
            // 試料台。細かいざらざらと、光・できごとの明るさ
            float a = fbm(w / 5.5), rough = ((a - fbm((w + float2(.8, -.8)) / 5.5)) * .28 + (a - .47) * .16) * smoothstep(.4, 3., u.misc.y) + (n2 - .5) * .07;
            float g = .085 + rough + dot(c, float3(.35, .45, .35)) * .62;
            g *= 1 - .34 * smoothstep(.55, 1.5, length(in.uv));
            return float4(float3(g + grain(in.pos.xy, u.vent.w)), 1);
        }
        c += (hash(in.pos.xy) - .5) / 255;
        return float4(c, 1);
    }

    struct P { float4 pos [[position]]; float2 uv; float g; };
    vertex P crumbVert(uint v [[vertex_id]], uint i [[instance_id]], constant U &u [[buffer(0)]], constant float4 *s [[buffer(1)]]) {
        float2 q = float2(v & 1 ? 1 : -1, v & 2 ? 1 : -1);
        return { float4((s[i].xy + q * s[i].z - u.cam.xy) * u.cam.zw, 0, 1), q, s[i].w };
    }
    fragment float4 crumbFrag(P in [[stage_in]], constant U &u [[buffer(0)]]) { float r = length(in.uv);
        if (u.vent.z > 0) { float k = r / .55, z = sqrt(saturate(1 - k * k)), on = smoothstep(1., .85, k); float g = .34 + .34 * dot(float3(in.uv / .55, z), float3(-.45, .60, .66)) + .4 * pow(1 - z, 3); return float4(float3(g), 1) * on; }
        float  a = smoothstep(.45, .2, r) * .75 + exp(-r * r * 5) * .28; return float4(float3(.72, .92, .86) * a, a * .5) * in.g * smoothstep(1., .8, r); }

    struct C { float4 pos [[position]]; float2 p; float px; float4 a [[flat]], b [[flat]], c [[flat]], d [[flat]], tint [[flat]]; float t [[flat]]; };
    vertex C cellVert(uint v [[vertex_id]], uint i [[instance_id]], constant U &u [[buffer(0)]], constant I *s [[buffer(1)]]) {
        I k = s[i]; float2 p = float2(v & 1 ? 2.6 : -4.1, v & 2 ? 2.6 : -2.6), r = p * k.place.w;
        float co = cos(k.place.z), si = sin(k.place.z);
        float2 w = k.place.xy + float2(r.x * co - r.y * si, r.x * si + r.y * co);
        return { float4((w - u.cam.xy) * u.cam.zw, 0, 1), p, 1 / (k.place.w * u.misc.y), k.a, k.b, k.c, k.d, k.tint, u.misc.x };
    }
    static float dotAt(float2 p, float2 c, float r, float aa) { return smoothstep(r + aa, r - aa, distance(p, c)); }
    // 電子顕微鏡。表面だけが見え、ふちとでっぱりが白く光る
    static float bump(float2 p, float seed, float leaf) { float2 k = p * 4.2 + seed * 40; return noise(k) * .55 + noise(k * 2.7) * .25 + noise(k * 7.) * .10 * (1 + leaf); }
    static float4 electron(C in, float d, float r, float R, float th, float2 q, float el, float m, float s) {
        float2 p = in.p; float aa = in.px, flag = in.a.x, cilia = in.a.y, spine = in.a.z, sense = in.b.y, seed = in.b.w, stroke = in.c.x;
        float co = cos(in.d.w), si = sin(in.d.w); float3 L = normalize(float3(-.50, .62, .60));
        float g = 0, a = 0;
        // 体の落とす影
        float dark = d > 0 ? exp(-d * 5) * .55 : 1; a = dark;
        // べん毛
        { float x = -el * .90 - p.x, l = .4 + 2.3 * flag;
          if (x > 0 && x < l && flag > .08) { int n = 1 + (flag > .42) + (flag > .74);
            for (int j = 0; j < n; j++) { float o = (j - (n - 1) * .5) * .30, A = .21 * min(x * 1.4, 1.), f = x * 4.4 - stroke * 2.2 + j * 1.4, y = o * (1 + x * .5) + A * sin(f), e = A * 4.4 * cos(f), w = max(.075 * (1 - .55 * x / l), aa * .7);
                float u = (p.y - y) / sqrt(1 + e * e) / w, on = smoothstep(1 + aa / w, 1 - aa / w, abs(u)) * smoothstep(l, l * .85, x);
                g = mix(g, .50 + .26 * u * co + .38 * pow(abs(u), 3), on); a = max(a, on); } } }
        // せん毛
        if (cilia > .1 && d > -.03) { float l = .10 + .44 * cilia, v = cos(30 * (th + d * .30 * sin(th * 4 - stroke * 2.6))), on = smoothstep(.30, .62, v) * smoothstep(l, l * .72, d) * smoothstep(.1, .3, cilia);
            g = mix(g, .40 + .42 * smoothstep(.4, 1., v) - .22 * exp(-max(d, 0.) * 12), on); a = max(a, on); }
        // とげ
        if (spine > .1 && d > -.08) { float ns = 7 + floor(seed * 4), z = (fract(th * ns / 6.28318 + .5) - .5) * 6.28318 / ns * r, l = .12 + .85 * spine, w = .15 * (1 - max(d, 0.) / l) + .001, u = z / w;
            float on = smoothstep(aa, -aa, abs(z) - w) * step(d, l) * smoothstep(.1, .25, spine); g = mix(g, .52 + .30 * u + .34 * pow(abs(u), 4), on); a = max(a, on); }
        // 体の表面
        float body = smoothstep(aa, -aa, d);
        if (body > 0) {
            float k = saturate(r / max(R, .05)), z = sqrt(max(0., 1 - pow(k, 2.6))); float2 e = float2(.035, 0);
            float leaf = in.a.w, b0 = bump(p, seed, leaf); float2 db = float2(bump(p + e.xy, seed, leaf) - b0, bump(p + e.yx, seed, leaf) - b0) / e.x;
            float2 n2 = normalize(q + 1e-4) * k - db * .17 * (.35 + z);
            // 葉緑体や核は、下からのふくらみとして見える
            for (int i = 0; i < 10; i++) { float h = i * 2.4 + seed * 6, o = .42 + .32 * fract(i * .618 + seed); float2 v = p - float2(cos(h) * o * el, sin(h) * o / sqrt(el)); float on = smoothstep(.05 * i, .05 * i + .12, leaf); n2 += v * 5.5 * on * exp(-dot(v, v) * 60); }
            { float2 v = p - float2(-.20 * el, .06); n2 += v * 1.7 * exp(-dot(v, v) * 11); }
            if (sense > .3) { float2 v = p - float2(.56 * el * (1 - .35 * m), .42 / sqrt(el)); n2 += v * 9 * exp(-dot(v, v) * 90) * sense; }
            float3 N = normalize(float3(n2.x * co - n2.y * si, n2.x * si + n2.y * co, z + .22));
            float light = .25 + .55 * saturate(dot(N, L)) + .62 * pow(1 - saturate(N.z), 2.6) + (b0 - .45) * .16;
            // 口の奥は暗い
            light *= 1 - .72 * m * exp(-pow(th / .55, 2)) * smoothstep(-.42, -.05, d) * step(0., p.x);
            if (in.d.x > 0) light *= 1 - .75 * in.d.x * smoothstep(.60, .70, noise(p * 6 + seed * 9));
            if (in.c.y > .05) light *= 1 - .35 * in.c.y * exp(-pow(p.x / .10, 2));
            g = mix(g, light, body); a = max(a, body);
        }
        g += grain(in.pos.xy, s) * step(.02, g);
        if (in.d.z > 0) { float l = length(p), h = atan2(p.y, p.x) + in.t * .4, on = .9 * smoothstep(max(.035, aa) + aa, max(.035, aa) - aa, abs(l - 2.25)) * step(.25, fract(h * 8 / 6.28318)); g = mix(g, 1., on); a = max(a, on); }
        return float4(float3(saturate(g)) * smoothstep(0., .02, a) * (g > 0 ? 1 : 0), saturate(a));
    }
    fragment float4 cellFrag(C in [[stage_in]], constant U &u [[buffer(0)]]) {
        float2 p = in.p; float aa = in.px, t = in.t;
        float flag = in.a.x, cilia = in.a.y, spine = in.a.z, leaf = in.a.w, jaw = in.b.x, sense = in.b.y, lobe = in.b.z, seed = in.b.w, stroke = in.c.x, ripe = in.c.y;
        float el = 1 + .5 * flag + .25 * ripe;
        float2 q = float2(p.x / el, p.y * sqrt(el));
        float r = length(q), th = atan2(q.y, q.x);
        // 何もないところは、すぐに終わる
        float far = 1.30 + .27 * lobe + max(.10 + .44 * cilia, .12 + .85 * spine) * step(.1, max(cilia, spine));
        bool tail = p.x < -el * .85 && flag > .08 && abs(p.y) < .75 && p.x > -el * .90 - .45 - 2.3 * flag;
        if (r > far && !tail && in.d.z == 0) { float o = r - 1; if (u.vent.z > 0) return float4(0, 0, 0, exp(-o * 5) * .55 * smoothstep(0., .25, in.c.z)); if (r > far + .5) discard_fragment(); return float4(in.tint.rgb * exp(-o * 4.5) * .085 * in.c.z, 0); }
        float k = 3 + floor(seed * 5);
        float R = 1 + lobe * .27 * cos(k * th + sin(t * .7 + seed * 20) * .35) + .022 * sin(5 * th + t * 1.4 + seed * 9);
        R -= ripe * .46 * exp(-pow(cos(th) * 3.2, 2));
        float m = smoothstep(.14, .55, jaw), open = .5 + .5 * sin(t * 2.4 + seed * 30);
        R -= m * .62 * exp(-pow(th / (.26 + .20 * open), 2));
        float d = r - R, in1 = smoothstep(aa, -aa, d);
        if (u.vent.z > 0) {
            float fade = smoothstep(0., .25, in.c.z);
            if (in.c.w > 0) fade *= smoothstep(in.c.w - .12, in.c.w + .12, noise(p * 5 + seed * 7));
            return electron(in, d, r, R, th, q, el, m, u.vent.w) * fade;
        }
        float lw = max(.05, aa * .8);
        float3 col = in.tint.rgb, light = 0; float cover = 0;

        // せん毛
        if (cilia > .1 && d > -.03) { float L = .10 + .44 * cilia, s = .5 + .5 * cos(30 * (th + d * .30 * sin(th * 4 - stroke * 2.6)));
            light += col * smoothstep(.70, .97, s) * smoothstep(L, L * .25, d) * smoothstep(.1, .3, cilia) * .62; }
        // とげ
        if (spine > .1 && d > -.08) { float ns = 7 + floor(seed * 4), z = (fract(th * ns / 6.28318 + .5) - .5) * 6.28318 / ns * r, L = .12 + .85 * spine, w = .13 * (1 - max(d, 0.) / L);
            float s = smoothstep(aa, -aa, abs(z) - w) * step(d, L) * smoothstep(.1, .25, spine); light += mix(col, float3(1), .45) * s * .8; cover += s * .5; }
        // べん毛
        { float s = -el * .90 - p.x, L = .4 + 2.3 * flag;
          if (s > 0 && s < L && flag > .08) { int n = 1 + (flag > .42) + (flag > .74);
            for (int j = 0; j < n; j++) { float o = (j - (n - 1) * .5) * .30, A = .21 * min(s * 1.4, 1.), f = s * 4.4 - stroke * 2.2 + j * 1.4;
                float y = o * (1 + s * .5) + A * sin(f), g = A * 4.4 * cos(f), w = max(.055 * (1 - .65 * s / L), aa * .6);
                light += col * smoothstep(w + aa, w - aa, abs(p.y - y) / sqrt(1 + g * g)) * smoothstep(L, L * .6, s) * .85; } } }

        // 体。ふちほど明るく、中はすきとおる
        if (d < aa) {
        float thin = noise(p * 3.5 + seed * 40 + t * .12);
        light += col * in1 * (.13 + .10 * thin + .42 * exp(d * 6.5));
        cover += in1 * .34;
        }
        light += mix(col, float3(1), .30) * exp(-pow(d / lw, 2)) * .80;
        light += col * exp(-pow((d + .15) / max(.035, aa), 2)) * in1 * .26;
        light += col * (d > 0 ? exp(-d * 4.5) : 1.) * .085;
        if (d < aa) {   // ここから体の中
        // 核
        float2 nc = float2(-.20 * el, .06); float dn = distance(p, nc);
        if (ripe > .05) dn = min(distance(p, float2(-.55 * el * ripe, 0)), distance(p, float2(.55 * el * ripe, 0)));
        float nr = .30; light += in1 * (col * .30 * smoothstep(nr + aa, nr - aa, dn) + mix(col, float3(1), .4) * .55 * exp(-pow((dn - nr) / max(.035, aa * .8), 2)) + float3(.9) * .5 * smoothstep(.09 + aa, .09 - aa, dn));
        // 葉緑体とつぶ
        for (int i = 0; i < 10; i++) { float a = i * 2.4 + seed * 6 + t * .10, e = .42 + .32 * fract(i * .618 + seed); float2 c = float2(cos(a) * e * el, sin(a) * e / sqrt(el));
            float on = smoothstep(.05 * i, .05 * i + .12, leaf);
            light += in1 * (float3(.42, 1., .45) * .62 * on * dotAt(p, c, .105, max(aa, .03)) + col * .35 * (1 - on) * dotAt(p, c, .045, max(aa, .02))); }
        // 食べたもの
        if (in.d.y > 0) light += in1 * float3(1, .55, .25) * .75 * in.d.y * smoothstep(.36, .16, distance(p, float2(.22 * el, -.12)));
        // 眼点
        if (sense > .3) { float2 c = float2(.56 * el * (1 - .35 * m), .42 / sqrt(el)); float e = .06 + .09 * sense; light += in1 * (float3(1, .30, .18) * dotAt(p, c, e, aa) + float3(1) * .8 * dotAt(p, c + e * .3, e * .3, aa)); cover += in1 * .3 * dotAt(p, c, e, aa); }
        }
        // 病気
        if (in.d.x > 0) { float s = smoothstep(.62, .75, noise(p * 7 + seed * 9)); light = mix(light, light * float3(1.1, 1., .35) + float3(.75, .7, .1) * s * in1 * .8, in.d.x); }
        // 観察中の目じるし
        if (in.d.z > 0) { float l = length(p), a = atan2(p.y, p.x) + t * .4; light += float3(1) * .85 * smoothstep(max(.035, aa) + aa, max(.035, aa) - aa, abs(l - 2.25)) * step(.25, fract(a * 8 / 6.28318)); }
        float fade = in.c.z;
        if (in.c.w > 0) fade *= smoothstep(in.c.w - .15, in.c.w + .15, noise(p * 5 + seed * 7));
        return float4(light, clamp(cover, 0., .8)) * fade;
    }
    """
}
