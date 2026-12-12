import Foundation

/// A parsed Prometheus text-format scrape.
struct Scrape {
    var series: [String: Double] = [:]   // key as printed: name{label="v"}
    var byName: [String: Double] = [:]   // sum over all label sets
    var time = Date()

    func value(_ ref: String) -> Double? { series[ref] ?? byName[ref] }

    static func parse(_ text: String, at time: Date = Date()) -> Scrape {
        var s = Scrape(); s.time = time
        let ws: (Character) -> Bool = { $0 == " " || $0 == "\t" }
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.drop(while: ws)
            if line.isEmpty || line.first == "#" { continue }
            let name: Substring, key: String, rest: Substring
            let firstSpace = line.firstIndex(where: ws) ?? line.endIndex
            if let br = line.firstIndex(of: "{"), br < firstSpace {
                var i = line.index(after: br), inQ = false, esc = false
                var close: String.Index?
                while i < line.endIndex {
                    let c = line[i]
                    if esc { esc = false }
                    else if c == "\\" && inQ { esc = true }
                    else if c == "\"" { inQ.toggle() }
                    else if c == "}" && !inQ { close = i; break }
                    i = line.index(after: i)
                }
                guard let close else { continue }
                name = line[..<br]
                key = String(line[...close])
                rest = line[line.index(after: close)...]
            } else {
                guard firstSpace < line.endIndex else { continue }
                name = line[..<firstSpace]
                key = String(name)
                rest = line[firstSpace...]
            }
            guard let vs = rest.split(whereSeparator: ws).first, let v = parseValue(vs), v.isFinite else { continue }
            s.series[key] = v
            s.byName[String(name), default: 0] += v
        }
        return s
    }

    private static func parseValue(_ t: Substring) -> Double? {
        switch t {
        case "NaN", "nan": return .nan
        case "+Inf", "Inf", "inf": return .infinity
        case "-Inf", "-inf": return -.infinity
        default: return Double(t)
        }
    }
}
