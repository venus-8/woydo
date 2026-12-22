import Darwin
import Foundation

/// Subnet membership for the client -> network recipe.
enum IPAddress {
    static func bytes(_ text: String) -> [UInt8]? {
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 {
            return withUnsafeBytes(of: &v4) { Array($0) }
        }
        var v6 = in6_addr()
        // A zone suffix (fe80::1%en0) is not part of the address.
        let bare = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
        if inet_pton(AF_INET6, bare, &v6) == 1 {
            return withUnsafeBytes(of: &v6) { Array($0) }
        }
        return nil
    }

    static func contains(prefix: String, mask: Int, address: String) -> Bool {
        guard let net = bytes(prefix), let addr = bytes(address), net.count == addr.count,
              (0...net.count * 8).contains(mask) else { return false }
        let full = mask / 8
        if full > 0, Array(net[..<full]) != Array(addr[..<full]) { return false }
        let rest = mask % 8
        if rest == 0 { return true }
        let bitmask = UInt8(truncatingIfNeeded: 0xFF << (8 - rest))
        return net[full] & bitmask == addr[full] & bitmask
    }

    static func isLinkLocal(_ address: String) -> Bool {
        address.lowercased().hasPrefix("fe80:")
    }
}
