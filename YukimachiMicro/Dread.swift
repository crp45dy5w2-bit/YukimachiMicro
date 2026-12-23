import AVFoundation

/// 海をゆさぶるできごとの音。鈴と同じで、その場で合成する
final class Dread {
    enum Voice { case rumble, crack, moan }
    /// 音を作るのに時間がかかるので、画面を止めないように裏でおこなう
    private static let queue = DispatchQueue(label: "sound.drea", qos: .userInitiated)
    static let shared = Dread()
    private let engine = AVAudioEngine(), player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var ready = false, count = 0
    private var made: [Voice: AVAudioPCMBuffer] = [:]
    private init() {}

    func play(_ v: Voice) {
        guard !UserDefaults.standard.bool(forKey: Bell.mutedKey) else { return }
        Self.queue.async { self.sound(v) }
    }
    private func sound(_ v: Voice) {
        if !ready {
            ready = true
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.22
        }
        if !engine.isRunning {
            do { try engine.start() } catch { NSLog("YukimachiMicro: dread start failed: \(error)"); return }
        }
        let b = made[v] ?? buffer(Self.synthesize(v, format.sampleRate))
        made[v] = b
        count += 1
        let mine = count
        player.scheduleBuffer(b, at: nil, options: .interrupts, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Self.queue.async { if let self, self.count == mine { self.engine.pause() } }
        }
        player.play()
    }

    private static func synthesize(_ v: Voice, _ sr: Double) -> [Float] {
        var dice = Dice(state: 9), low = 0.0, lower = 0.0, phase = 0.0
        let length = v == .moan ? 5.0 : v == .rumble ? 5.5 : 3.5, n = Int(sr * length)
        var out = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sr, noise = dice.unit() * 2 - 1
            switch v {
            case .rumble: // ごごごご
                low += (noise - low) * 0.012
                lower += (low - lower) * 0.012
                out[i] = (lower * 9 + sin(2 * .pi * 41 * t) * 0.12) * (0.65 + 0.35 * sin(2 * .pi * 7 * t)) * min(1, t / 0.8)
            case .crack: // ぴしゃっ、ごろごろ
                low += (noise - low) * 0.02
                out[i] = noise * exp(-t * 22) * 0.6 + low * 3 * exp(-t * 1.3) * (0.6 + 0.4 * sin(2 * .pi * 5 * t))
            case .moan: // ひゅうう、どろどろ
                let f = 430 + 170 * sin(min(1, t / 2.2) * .pi) + 9 * sin(2 * .pi * 5.5 * t)
                phase += 2 * .pi * f / sr
                low += (noise - low) * 0.05
                let beat = (t * 6).truncatingRemainder(dividingBy: 1) / 6
                out[i] = sin(phase) * 0.4 * min(1, t / 0.5) * exp(-max(0, t - 1.6) * 1.2) + low * 0.25 * min(1, t)
                    + sin(2 * .pi * 62 * beat) * exp(-beat * 22) * min(1, t / 2) * 0.55
            }
        }
        let peak = out.map(abs).max() ?? 1
        return out.enumerated().map { i, x in Float(x / peak * 0.8 * min(1, Double(n - i) / (sr * 1.2))) }
    }

    private func buffer(_ s: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!
        b.frameLength = AVAudioFrameCount(s.count)
        s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
        return b
    }
}
