import AppKit

/// 撮った視野の下に、学名・倍率・目盛りをつけて、写真として残す
@MainActor
enum Darkroom {
    static let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Yukimachi micro")

    /// scale は、海の 1 単位が画面で何ポイントか。5 単位が 1 µm
    static func print(_ shot: CGImage, name: String, latin: Bool, note: String, magnification: Int, scale: CGFloat, width: CGFloat) throws -> URL {
        let w = CGFloat(shot.width), k = w / 1200, bar = 74 * k, h = CGFloat(shot.height)
        guard let c = CGContext(data: nil, width: shot.width, height: shot.height + Int(bar), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: bar))
        c.draw(shot, in: CGRect(x: 0, y: bar, width: w, height: h))
        c.setFillColor(CGColor(gray: 0.85, alpha: 1)); c.fill(CGRect(x: 0, y: bar - 1.2 * k, width: w, height: 1.2 * k))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        func text(_ s: String, _ size: CGFloat, x: CGFloat, y: CGFloat, italic: Bool = false, right: Bool = false, gray: CGFloat = 1) {
            var f = NSFont.monospacedDigitSystemFont(ofSize: size * k, weight: .regular)
            if italic, let d = NSFont.systemFont(ofSize: size * k, weight: .medium).fontDescriptor.withDesign(.serif)?.withSymbolicTraits(.italic), let i = NSFont(descriptor: d, size: size * k) { f = i }
            let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(white: gray, alpha: 1)])
            a.draw(at: CGPoint(x: right ? x - a.size().width : x, y: y))
        }
        let edge = 22 * k, date = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
        text(name, 21, x: edge, y: 34 * k, italic: latin)
        text(note, 12, x: edge, y: 13 * k, gray: 0.72)
        text("Yukimachi micro.　" + date, 12, x: w - edge, y: 13 * k, right: true, gray: 0.72)
        // 目盛り。写真の幅の 1 割から 2 割くらいになる、きりのいい長さ
        let perMicron = scale * 5 * w / width
        let micron = [1.0, 2, 5, 10, 20, 50].last { CGFloat($0) * perMicron < w * 0.2 } ?? 1, length = CGFloat(micron) * perMicron
        let label = "\(Int(micron)) µm", mid = w - edge - length
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: mid, y: 46 * k, width: length, height: 2.4 * k))
        for x in [mid, w - edge - 2.4 * k] { c.fill(CGRect(x: x, y: 41 * k, width: 2.4 * k, height: 12.4 * k)) }
        text(label, 16, x: mid - 14 * k, y: 37 * k, right: true)
        text("×\(magnification.formatted())", 16, x: mid - 104 * k, y: 37 * k, right: true)
        NSGraphicsContext.restoreGraphicsState()

        guard let out = c.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        // 同じ秒に撮っても、前の写真を上書きしない
        let base = f.string(from: Date()) + " " + name
        var url = folder.appendingPathComponent(base + ".png"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(base) \(n).png"); n += 1 }
        try png.write(to: url, options: .withoutOverwriting)
        return url
    }
}
