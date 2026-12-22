import Foundation

enum Formatting {
    static func duration(_ seconds: Int) -> String {
        let days = seconds / 86400
        let hours = seconds % 86400 / 3600
        let minutes = seconds % 3600 / 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m \(seconds % 60)s"
    }

    /// ubus reports the load average scaled by 65536.
    static func load(_ values: [Int]?) -> String? {
        guard let values, !values.isEmpty else { return nil }
        return values.prefix(3).map { String(format: "%.2f", Double($0) / 65536) }.joined(separator: "  ")
    }

    static func memory(_ memory: SystemInfo.Memory?) -> String? {
        guard let total = memory?.total, total > 0 else { return nil }
        let free = memory?.available ?? memory?.free ?? 0
        let format = ByteCountFormatter()
        format.countStyle = .memory
        return "\(format.string(fromByteCount: Int64(total - free))) of \(format.string(fromByteCount: Int64(total)))"
    }

    /// kbit/s -> "960.7 Mbit/s"
    static func rate(_ kbit: Int?) -> String? {
        guard let kbit else { return nil }
        return String(format: "%.1f Mbit/s", Double(kbit) / 1000)
    }

    static func signal(_ dbm: Int?) -> String? {
        dbm.map { "\($0) dBm" }
    }

    static func policy(_ policy: String) -> String {
        policy == "none" ? "ISP" : policy
    }
}
