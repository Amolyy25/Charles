import CryptoKit
import Foundation

/// Normalisation + hash8. Doit reproduire EXACTEMENT `app/normalize.py` du backend
/// (cf. tests/vectors.json). Module pur : aucune dépendance UI.
public enum Normalizer {
    public enum Failure: Error, Equatable { case emptyHost, invalidHost }

    // MARK: Domaine

    public static func normalizeDomain(_ value: String) throws -> String {
        var host = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // IPv6 littérale : on garde "[...]" sans le port.
        if host.hasPrefix("[") {
            guard let end = host.firstIndex(of: "]") else { throw Failure.invalidHost }
            return String(host[...end])
        }
        // Port (":digits" final, éventuellement vide).
        if let colon = host.lastIndex(of: ":"),
           host[host.index(after: colon)...].allSatisfy(\.isASCIIDigit) {
            host = String(host[..<colon])
        }
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { throw Failure.emptyHost }

        if !host.unicodeScalars.allSatisfy(\.isASCII) {
            host = try toASCII(host)
        }
        if host.hasPrefix("www."), host.count > 4 { host.removeFirst(4) }
        return host
    }

    /// IDNA simplifié (UTS46 : NFKC + minuscules, séparateurs unicode → "."), puis punycode par label.
    private static func toASCII(_ host: String) throws -> String {
        let mapped = host.precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "．", with: ".")
            .replacingOccurrences(of: "｡", with: ".")
        let labels = try mapped.split(separator: ".", omittingEmptySubsequences: false).map { label -> String in
            let label = String(label)
            if label.unicodeScalars.allSatisfy(\.isASCII) { return label }
            guard let encoded = Punycode.encode(label) else { throw Failure.invalidHost }
            return "xn--" + encoded
        }
        return labels.joined(separator: ".")
    }

    // MARK: URL

    public static func normalizeURL(_ value: String) throws -> String {
        var rest = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = rest.range(of: #"^(?:[A-Za-z][A-Za-z0-9+.\-]*:)?//"#, options: .regularExpression) {
            rest.removeSubrange(range)
        }
        let end = rest.firstIndex(where: { "/?#".contains($0) }) ?? rest.endIndex
        let authority = rest[..<end]
        let remainder = rest[end...]
        let hostPart = authority.split(separator: "@", omittingEmptySubsequences: false).last ?? ""
        let host = try normalizeDomain(String(hostPart))

        var path = String(remainder.prefix(while: { $0 != "?" && $0 != "#" }))
        while path.hasSuffix("/") { path.removeLast() }
        return host + path
    }

    // MARK: Hash

    public static func hash8(of normalized: String) -> Hash8 {
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let value = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return Hash8(value)
    }
}

/// 8 octets, ordre numérique big-endian == ordre lexicographique des octets.
public struct Hash8: Hashable, Sendable {
    public let value: UInt64
    public init(_ value: UInt64) { self.value = value }
    public var hex: String { String(format: "%016llx", value) }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

// MARK: - Punycode (RFC 3492)

enum Punycode {
    private static let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700

    static func encode(_ input: String) -> String? {
        let scalars = input.unicodeScalars.map { Int($0.value) }
        var output = String(String.UnicodeScalarView(input.unicodeScalars.filter(\.isASCII)))
        let basicCount = output.unicodeScalars.count
        var handled = basicCount
        if basicCount > 0 { output.append("-") }

        var n = 128, delta = 0, bias = 72
        while handled < scalars.count {
            guard let m = scalars.filter({ $0 >= n }).min() else { return nil }
            let (inc, overflow) = (m - n).multipliedReportingOverflow(by: handled + 1)
            guard !overflow else { return nil }
            delta += inc
            n = m
            for c in scalars {
                if c < n { delta += 1 }
                if c == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta: delta, points: handled + 1, first: handled == basicCount)
                    delta = 0
                    handled += 1
                }
            }
            delta += 1
            n += 1
        }
        return output
    }

    private static func adapt(delta: Int, points: Int, first: Bool) -> Int {
        var d = first ? delta / damp : delta / 2
        d += d / points
        var k = 0
        while d > ((base - tMin) * tMax) / 2 {
            d /= base - tMin
            k += base
        }
        return k + (base - tMin + 1) * d / (d + skew)
    }

    private static func digit(_ d: Int) -> Character {
        Character(UnicodeScalar(UInt8(d < 26 ? d + 97 : d + 22)))
    }
}
