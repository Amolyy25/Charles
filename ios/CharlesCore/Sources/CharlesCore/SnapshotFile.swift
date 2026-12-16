import Foundation

/// Lecteur du snapshot binaire "LNKSF1" (big-endian) :
/// magic(6) · version u32 · nDomains u32 · nUrls u32 · nDomains×8 triés · nUrls×8 triés.
/// Le fichier est mappé en mémoire (jamais chargé entièrement) ; recherche par dichotomie.
public struct SnapshotFile: Sendable {
    public static let magic = Data("LNKSF1".utf8)
    static let headerSize = 18

    public let version: UInt32
    public let domainCount: Int
    public let urlCount: Int
    private let data: Data

    public init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: Data) throws {
        guard data.count >= Self.headerSize, data.prefix(6) == Self.magic else { throw CharlesError.badResponse }
        let (version, nDomains, nUrls) = data.withUnsafeBytes { raw -> (UInt32, Int, Int) in
            func u32(_ offset: Int) -> UInt32 { raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self).bigEndian }
            return (u32(6), Int(u32(10)), Int(u32(14)))
        }
        // La taille doit correspondre exactement : refuse tout fichier tronqué ou corrompu.
        guard data.count == Self.headerSize + 8 * (nDomains + nUrls) else { throw CharlesError.badResponse }
        self.version = version
        self.domainCount = nDomains
        self.urlCount = nUrls
        self.data = data
    }

    public func containsDomain(_ hash: Hash8) -> Bool {
        search(hash, start: Self.headerSize, count: domainCount)
    }

    public func containsURL(_ hash: Hash8) -> Bool {
        search(hash, start: Self.headerSize + 8 * domainCount, count: urlCount)
    }

    private func search(_ target: Hash8, start: Int, count: Int) -> Bool {
        data.withUnsafeBytes { raw in
            var low = 0, high = count - 1
            while low <= high {
                let mid = low + (high - low) / 2
                let value = raw.loadUnaligned(fromByteOffset: start + 8 * mid, as: UInt64.self).bigEndian
                if value == target.value { return true }
                if value < target.value { low = mid + 1 } else { high = mid - 1 }
            }
            return false
        }
    }

    /// Construit un snapshot binaire (tests, previews). Trie et dédoublonne.
    public static func build(version: UInt32, domains: [Hash8], urls: [Hash8]) -> Data {
        func be32(_ v: UInt32) -> [UInt8] { withUnsafeBytes(of: v.bigEndian, Array.init) }
        func be64(_ v: UInt64) -> [UInt8] { withUnsafeBytes(of: v.bigEndian, Array.init) }
        let d = Set(domains.map(\.value)).sorted(), u = Set(urls.map(\.value)).sorted()
        var out = Data(magic)
        out.append(contentsOf: be32(version) + be32(UInt32(d.count)) + be32(UInt32(u.count)))
        for v in d + u { out.append(contentsOf: be64(v)) }
        return out
    }
}
