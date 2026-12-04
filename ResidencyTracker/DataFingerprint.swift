import Foundation
import CryptoKit

/// A checksum of a set of entries, printed on reports so a report can be matched to the data
/// (or backup) it came from. Any change to an entry's day, location, status, source or
/// coordinates changes the fingerprint; the order entries are stored in doesn't.
struct DataFingerprint: Equatable {
    let hex: String
    let entryCount: Int

    /// The first 16 hex digits in groups of four, e.g. "3F2A-91C0-77D4-0B1E".
    var short: String {
        stride(from: 0, to: 16, by: 4)
            .map { offset in
                let start = hex.index(hex.startIndex, offsetBy: offset)
                return String(hex[start..<hex.index(start, offsetBy: 4)])
            }
            .joined(separator: "-")
            .uppercased()
    }

    init(records: [ResidencyTracker]) {
        let lines = records
            .map { record in
                [
                    record.effectiveDayKey,
                    record.locationKey,
                    record.locationName ?? "",
                    record.status ?? "",
                    record.source ?? "",
                    String(format: "%.5f", record.latitude ?? 0),
                    String(format: "%.5f", record.longitude ?? 0)
                ].joined(separator: "|")
            }
            .sorted()
        let digest = SHA256.hash(data: Data(lines.joined(separator: "\n").utf8))
        hex = digest.map { String(format: "%02x", $0) }.joined()
        entryCount = records.count
    }
}
