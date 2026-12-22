import Darwin
import Foundation

/// Reads the active IPv4 and IPv6 default routes from the BSD routing table. The route-table ABI is not
/// exposed by the iOS SDK, so this parser keeps the wire offsets local and fails closed.
enum DefaultGateway {
    struct Candidate: Equatable, Identifiable {
        enum Family: String {
            case ipv4 = "IPv4"
            case ipv6 = "IPv6"
            case uniqueLocal = "IPv6 ULA"
            case linkLocal = "IPv6 Link"
        }

        let address: String
        let family: Family
        let interface: String?
        var id: String { address }
    }

    struct Discovery {
        let candidates: [Candidate]
        let preferred: Candidate?
    }

    static func discover() -> Discovery {
        discover(ipv4: routeTable(AF_INET), ipv6: routeTable(AF_INET6))
    }

    static func discover(
        ipv4: Data?, ipv6: Data?, interfaceName resolveInterface: (UInt16) -> String? = interfaceName
    ) -> Discovery {
        let v6 = ipv6.flatMap { parseIPv6($0, interfaceName: resolveInterface) } ?? []
        let v4 = ipv4.flatMap { parseIPv4($0, interfaceName: resolveInterface) } ?? []
        // A single Wi‑Fi or Ethernet IPv6 route takes precedence over cellular routes.
        // An ambiguous IPv6 table falls back to IPv4 just as it did before showing the list.
        let ethernet = v6.filter { $0.interface?.hasPrefix("en") == true }
        let preferredIPv6 = ethernet.isEmpty ? uniqueAddress(v6) : (ethernet.count == 1 ? ethernet.first : nil)
        let preferred = preferredIPv6 ?? uniqueAddress(v4)
        var seen = Set<String>()
        let candidates = (v6 + v4)
            .filter { seen.insert($0.id).inserted }
            .map { candidate in
                guard let preferred, preferred.id == candidate.id else { return candidate }
                return preferred
            }
        return Discovery(candidates: candidates, preferred: preferred)
    }

    private static func uniqueAddress(_ candidates: [Candidate]) -> Candidate? {
        Set(candidates.map(\.id)).count == 1 ? candidates.first : nil
    }

    private static func routeTable(_ family: Int32) -> Data? {
        // NET_RT_DUMP is 1 in Darwin's route MIB.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, family, 1, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes { raw in
            sysctl(&mib, u_int(mib.count), raw.baseAddress, &length, nil, 0)
        }
        guard result == 0 else { return nil }
        data.count = length
        return data
    }

    private static func parseIPv4(_ data: Data, interfaceName resolveInterface: (UInt16) -> String?) -> [Candidate]? {
        let bytes = [UInt8](data)
        var offset = 0
        var candidates: [Candidate] = []
        // sizeof(struct rt_msghdr) on 64-bit Darwin; sockaddr payloads follow this fixed header.
        let headerSize = 92
        while offset < bytes.count {
            guard offset + headerSize <= bytes.count else { return nil }
            let recordLength = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            guard recordLength >= headerSize, offset + recordLength <= bytes.count else { return nil }
            let flags = readUInt32(bytes, offset + 8)
            let addresses = readUInt32(bytes, offset + 12)
            guard flags & 0x1 != 0, flags & 0x2 != 0 else { offset += recordLength; continue } // UP + GATEWAY

            var addressOffset = offset + headerSize
            var destination: [UInt8]?
            var gateway: [UInt8]?
            var netmask: [UInt8]?
            // Only DST, GATEWAY, and NETMASK affect default-route selection. Later sockaddr
            // entries (IFA/IFP/...) vary by interface and are not needed to return the gateway.
            for bit in 0..<3 where addresses & (1 << bit) != 0 {
                if bit == 2, addressOffset == offset + recordLength { continue } // Empty trailing netmask sockaddr.
                guard addressOffset + 2 <= offset + recordLength else { return nil }
                let sockaddrLength = Int(bytes[addressOffset])
                if sockaddrLength == 0 {
                    addressOffset += 8
                    continue
                }
                guard sockaddrLength >= 2, addressOffset + sockaddrLength <= offset + recordLength else { return nil }
                let family = bytes[addressOffset + 1]
                if bit == 0, family == UInt8(AF_INET), sockaddrLength >= 8 {
                    destination = Array(bytes[(addressOffset + 4)..<(addressOffset + 8)])
                } else if bit == 1, family == UInt8(AF_INET), sockaddrLength >= 8 {
                    gateway = Array(bytes[(addressOffset + 4)..<(addressOffset + 8)])
                } else if bit == 2, family == UInt8(AF_INET), sockaddrLength >= 8 {
                    netmask = Array(bytes[(addressOffset + 4)..<(addressOffset + 8)])
                }
                addressOffset += (sockaddrLength + 7) & ~7
            }
            if destination == [0, 0, 0, 0], netmask == nil || netmask == [0, 0, 0, 0],
               let gateway, gateway != [0, 0, 0, 0] {
                let address = gateway.map(String.init).joined(separator: ".")
                let index = readUInt16(bytes, offset + 4)
                candidates.append(Candidate(address: address, family: .ipv4, interface: resolveInterface(index)))
            }
            offset += recordLength
        }
        return candidates
    }

    private static func parseIPv6(_ data: Data, interfaceName resolveInterface: (UInt16) -> String?) -> [Candidate]? {
        let bytes = [UInt8](data)
        var offset = 0
        var candidates: [Candidate] = []
        let headerSize = 92
        while offset < bytes.count {
            guard offset + headerSize <= bytes.count else { return nil }
            let recordLength = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            guard recordLength >= headerSize, offset + recordLength <= bytes.count else { return nil }
            let flags = readUInt32(bytes, offset + 8)
            let addresses = readUInt32(bytes, offset + 12)
            let interfaceIndex = readUInt16(bytes, offset + 4)
            guard flags & 0x3 == 0x3 else { offset += recordLength; continue }
            var addressOffset = offset + headerSize
            var destination: [UInt8]?
            var gateway: [UInt8]?
            var mask: [UInt8]?
            for bit in 0..<3 where addresses & (1 << bit) != 0 {
                if bit == 2, addressOffset == offset + recordLength { continue }
                guard addressOffset + 2 <= offset + recordLength else { return nil }
                let size = Int(bytes[addressOffset])
                if size == 0 { addressOffset += 8; continue }
                guard size >= 2, addressOffset + size <= offset + recordLength else { return nil }
                let family = bytes[addressOffset + 1]
                if family == UInt8(AF_INET6), size >= 24 {
                    let address = Array(bytes[(addressOffset + 8)..<(addressOffset + 24)])
                    if bit == 0 { destination = address }
                    if bit == 1 { gateway = address }
                    if bit == 2 { mask = address }
                }
                addressOffset += (size + 3) & ~3
            }
            if destination == [UInt8](repeating: 0, count: 16),
               mask == nil || mask == [UInt8](repeating: 0, count: 16),
               let gateway, gateway != [UInt8](repeating: 0, count: 16),
               let interfaceName = resolveInterface(interfaceIndex),
               !["utun", "lo", "awdl"].contains(where: interfaceName.hasPrefix),
               let compact = ipv6String(scopedAddress(gateway, interfaceIndex: interfaceIndex)) {
                let isLinkLocal = gateway[0] == 0xfe && gateway[1] & 0xc0 == 0x80
                let scoped = isLinkLocal ? "%25\(interfaceName)" : ""
                let family: Candidate.Family
                if isLinkLocal {
                    family = .linkLocal
                } else {
                    family = gateway[0] & 0xfe == 0xfc ? .uniqueLocal : .ipv6
                }
                candidates.append(Candidate(address: "[\(compact)\(scoped)]", family: family, interface: interfaceName))
            }
            offset += recordLength
        }
        return candidates
    }

    private static func interfaceName(index: UInt16) -> String? {
        var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        return if_indextoname(UInt32(index), &name).map { String(cString: $0) }
    }

    private static func ipv6String(_ address: [UInt8]) -> String? {
        guard address.count == 16 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        var raw = address
        return raw.withUnsafeMutableBytes { bytes in
            guard let pointer = inet_ntop(AF_INET6, bytes.baseAddress, &buffer, socklen_t(buffer.count)) else { return nil }
            return String(cString: pointer)
        }
    }

    private static func scopedAddress(_ address: [UInt8], interfaceIndex: UInt16) -> [UInt8] {
        guard address.count == 16, address[0] == 0xfe, address[1] & 0xc0 == 0x80,
              UInt16(address[2]) << 8 | UInt16(address[3]) == interfaceIndex else { return address }
        var result = address
        result[2] = 0
        result[3] = 0
        return result
    }

    private static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    private static func readUInt16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }
}
