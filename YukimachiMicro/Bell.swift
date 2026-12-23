import AVFoundation

/// 新しい種が生まれたときの小さな鈴「ちりん」。その場で合成する。音声ファイルは使わない。
final class Bell {
    /// 音を作るのに時間がかかるので、画面を止めないように裏でおこなう
    private static let queue = DispatchQueue(label: "sound.bell", qos: .userInitiated)
    static let shared = Bell()
    static let mutedKey = "muted"

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    /// 高さのちがう鈴を3つ
    private lazy var chimes = [1568.0, 1760.0, 2093.0].map { makeBuffer(Self.synthesize(f0: $0, sampleRate: format.sampleRate)) }
    private var prepared = false
    private var count = 0

    private init() {}

    func chime() {
        guard !UserDefaults.standard.bool(forKey: Self.mutedKey) else { return }
        Self.queue.async { self.ring() }
    }
    private func ring() {
        if !prepared {
            prepared = true
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.16
        }
        if !engine.isRunning {
            do { try engine.start() } catch {
                NSLog("YukimachiMicro: bell start failed: \(error)")
                return
            }
        }
        // 鳴り終わったら音の仕組みを休ませる。次の鈴が鳴りはじめていたら、そのまま
        count += 1
        let mine = count
        player.scheduleBuffer(chimes.randomElement()!, at: nil, options: .interrupts, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Self.queue.async { if let self, self.count == mine { self.engine.pause() } }
        }
        player.play()
    }

    private static func synthesize(f0: Double, sampleRate sr: Double) -> [Float] {
        let n = Int(sr * 2.4)
        let partials: [(ratio: Double, amp: Double, decay: Double)] = [
            (1.0, 1.0, 2.2), (1.003, 0.5, 2.4), (2.41, 0.32, 4.5), (3.9, 0.14, 8), (5.8, 0.06, 14),
        ]
        var out = [Double](repeating: 0, count: n)
        // ちり、りん、と二度ふれる
        for (delay, gain) in [(0.0, 0.45), (0.11, 1.0)] {
            let d = Int(sr * delay)
            for p in partials {
                let w = 2 * Double.pi * f0 * p.ratio / sr
                for i in d..<n {
                    let t = Double(i - d) / sr
                    out[i] += gain * sin(w * Double(i - d)) * (1 - exp(-t * 500)) * exp(-t * p.decay) * p.amp
                }
            }
        }
        let peak = out.map { abs($0) }.max() ?? 1
        return out.enumerated().map { i, v in Float(v / peak * 0.7 * min(1, Double(n - i) / (sr * 0.4))) }
    }

    private func makeBuffer(_ samples: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        b.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return b
    }
}
