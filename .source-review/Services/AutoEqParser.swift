import Foundation

/// รายการหูฟังหนึ่งรายการใน AutoEq `results/INDEX.md`
struct AutoEqEntry: Identifiable, Hashable, Codable {
    /// path เทียบกับโฟลเดอร์ results เช่น "oratory1990/over-ear/Sennheiser HD 650"
    let path: String
    let name: String
    let source: String
    let form: String

    var id: String { path }
    /// ชื่อโฟลเดอร์/ไฟล์จริง (ใช้ประกอบชื่อไฟล์ ParametricEQ.txt)
    var folderName: String { path.split(separator: "/").last.map(String.init) ?? name }
}

/// ผลแปลงไฟล์ ParametricEQ.txt (รูปแบบ Equalizer APO)
struct AutoEqParametric: Equatable {
    var preampDB: Float
    var bands: [BandConfig]
}

/// ตัวแปลงข้อมูล AutoEq (MIT, https://github.com/jaakkopasanen/AutoEq) — ฟังก์ชันล้วน ทดสอบได้
enum AutoEqParser {

    static let rawBase = "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/"
    static var indexURL: URL { URL(string: rawBase + "INDEX.md")! }

    // MARK: - INDEX.md

    /// บรรทัดรูปแบบ `- [ชื่อ](./source/form/ชื่อ) by source on form`
    static func parseIndex(_ markdown: String) -> [AutoEqEntry] {
        guard let regex = try? NSRegularExpression(pattern: #"^\s*[-*]\s*\[(.+?)\]\((.+?)\)(.*)$"#) else { return [] }
        var result: [AutoEqEntry] = []
        var seen = Set<String>()
        markdown.enumerateLines { line, _ in
            let ns = line as NSString
            guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  m.numberOfRanges >= 3 else { return }
            let name = ns.substring(with: m.range(at: 1))
            var link = ns.substring(with: m.range(at: 2))
            if let r = link.range(of: "/results/") { link = String(link[r.upperBound...]) }
            if link.hasPrefix("./") { link.removeFirst(2) }
            let decoded = link.removingPercentEncoding ?? link
            let parts = decoded.split(separator: "/").map(String.init)
            guard parts.count >= 3, !seen.contains(decoded) else { return }
            seen.insert(decoded)
            result.append(AutoEqEntry(path: decoded, name: name, source: parts[0], form: parts[1]))
        }
        return result
    }

    /// URL ของไฟล์ในโฟลเดอร์หูฟัง เช่น suffix "ParametricEQ.txt"
    static func fileURL(for entry: AutoEqEntry, suffix: String) -> URL? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        let dir = entry.path.split(separator: "/").map { enc(String($0)) }.joined(separator: "/")
        return URL(string: rawBase + dir + "/" + enc("\(entry.folderName) \(suffix)"))
    }

    // MARK: - ParametricEQ.txt

    static func parseParametric(_ text: String) -> AutoEqParametric? {
        var preamp: Float = 0
        if let r = firstMatch(#"Preamp:\s*([-+]?\d+(?:\.\d+)?)\s*dB"#, in: text), let v = Float(r[1]) { preamp = v }

        guard let filter = try? NSRegularExpression(
            pattern: #"Filter\s*\d*:\s*(ON|OFF)\s+([A-Za-z]+)\s+Fc\s+([\d.]+)\s*Hz(?:\s+Gain\s+([-+]?[\d.]+)\s*dB)?(?:\s+Q\s+([\d.]+))?(?:\s+BW\s+Oct\s+([\d.]+))?"#,
            options: [.caseInsensitive]) else { return nil }

        var bands: [BandConfig] = []
        text.enumerateLines { line, _ in
            let ns = line as NSString
            guard let m = filter.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return }
            func group(_ i: Int) -> String? {
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            guard let typeCode = group(2), let type = filterType(for: typeCode),
                  let freq = group(3).flatMap(Float.init), freq.isFinite else { return }
            let enabled = (group(1) ?? "ON").uppercased() == "ON"
            let gain = group(4).flatMap(Float.init) ?? 0
            var q: Float? = group(5).flatMap(Float.init)
            if q == nil, let bw = group(6).flatMap(Float.init), bw > 0 {
                let p = pow(2, bw)
                q = p > 1 ? sqrt(p) / (p - 1) : nil
            }
            bands.append(BandConfig(type: type, frequency: freq, gainDB: gain, q: q ?? type.defaultQ,
                                    isEnabled: enabled).clamped())
        }
        guard !bands.isEmpty else { return nil }
        return AutoEqParametric(preampDB: preamp, bands: bands)
    }

    static func filterType(for code: String) -> FilterType? {
        switch code.uppercased() {
        case "PK", "PEQ": return .peak
        case "LSC", "LS": return .lowShelf
        case "HSC", "HS": return .highShelf
        case "LP", "LPQ": return .lowPass
        case "HP", "HPQ": return .highPass
        case "NO", "NOTCH": return .notch
        case "BP": return .bandPass
        case "AP": return .allPass
        default: return nil
        }
    }

    // MARK: - GraphicEQ.txt → 10 แบนด์

    static func graphicGains(from text: String) -> (gains: [Float], preamp: Float)? {
        guard let line = text.components(separatedBy: .newlines).first(where: {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("GraphicEQ:")
        }) else { return nil }
        let payload = line.components(separatedBy: ":").dropFirst().joined(separator: ":")
        var points: [(Float, Float)] = []
        for token in payload.split(separator: ";") {
            let v = token.split(whereSeparator: { $0.isWhitespace })
            guard v.count >= 2, let f = Float(v[0]), let g = Float(v[1]), f.isFinite, g.isFinite, f > 0 else { continue }
            points.append((f, g))
        }
        guard points.count >= 2 else { return nil }
        points.sort { $0.0 < $1.0 }

        func interpolate(_ f: Float) -> Float {
            if f <= points[0].0 { return points[0].1 }
            if f >= points[points.count - 1].0 { return points[points.count - 1].1 }
            for i in 0..<(points.count - 1) where f >= points[i].0 && f <= points[i + 1].0 {
                let a = points[i], b = points[i + 1]
                let t = Float(log(Double(f / a.0)) / log(Double(b.0 / a.0)))
                return a.1 + (b.1 - a.1) * t
            }
            return 0
        }
        let range = GraphicEQSpec.gainRange
        let gains = GraphicEQSpec.frequencies.map { min(max(interpolate($0), range.lowerBound), range.upperBound) }
        var preamp: Float = 0
        if let r = firstMatch(#"Preamp:\s*([-+]?\d+(?:\.\d+)?)\s*dB"#, in: text), let v = Float(r[1]) { preamp = v }
        return (gains, preamp)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : (text as NSString).substring(with: r)
        }
    }
}
