import Foundation
import Observation

@Observable
@MainActor
final class AppModel {
    enum Phase: Equatable { case launching, loggedOut, ready }

    struct Failure: Equatable {
        let code: AppErrorCode
        private let messageKey: String
        let raw: String?

        var message: String {
            L10n.string(messageKey, language: UserDefaults.standard.string(forKey: "app.language") ?? "ru")
        }

        var summary: String { code.display(message) }
        var details: String { [summary, raw].compactMap { $0 }.joined(separator: "\n") }

        init(_ error: UbusError) {
            self.init(error.code, key: error.messageKey, raw: error.raw)
        }

        init(_ code: AppErrorCode, key: String, raw: String? = nil) {
            self.code = code
            messageKey = key
            self.raw = raw
        }

        init?(_ error: any Error, fallback key: String) {
            if let error = error as? UbusError { self.init(error); return }
            if ErrorDiagnostic.isCancellation(error) { return nil }
            self.init(.unexpected, key: key, raw: ErrorDiagnostic.detail(error))
        }
    }

    let options: LaunchOptions

    var phase: Phase = .launching
    var selectedTab: AppTab = .router
    var selectedNetworkSection = "wifi"
    var selectedScreen: String?
    var grouping: ClientGrouping = .network
    var detailPath: [String] = []

    // Login form
    var address = ""
    var https = true
    var username = "root"
    var allowSelfSigned = false
    var password = ""
    var isBusy = false
    var loginFailure: Failure?
    var credentialWarning: Failure?
    var pendingCertificateTrust: (router: String, fingerprint: String)?

    // Loaded data
    var overview: RouterOverview?
    var overviewFailure: Failure?
    var clientsResult: ClientsResult?
    var clientsFailure: Failure?
    var controlData: ControlData?
    var controlFailure: Failure?
    var controlLoading = false
    var controlAPIUnavailable = false
    var controlAvailabilityFailure: Failure?
    var certificateSHA256: String?
    var connectedTo = ""
    var monitorInfo: SystemInfo?
    var monitorStats: MonitorStats?
    var monitorError: Failure?
    var monitorHistory: [MonitorPoint] = []
    var monitorTrafficByInterface: [String: [MonitorTrafficPoint]] = [:]
    var monitorCurrentTrafficByInterface: [String: MonitorTrafficPoint] = [:]
    var monitorInterfaceNames: [String] = []
    var storageMounts: [StorageReply.Mount] = []
    var storageMessage: Failure?
    var networkDevices: NetworkDevices?
    var networkDevicesMessage: Failure?
    var circle6Data: Circle6Reply?
    var circle6Failure: Failure?
    var connTopData: ConnTopReply?
    var connTopFailure: Failure?
    var tunnelConfig: TunnelConfigReply.Config?
    var tunnelConfigFailure: Failure?

    private var repository: RouterRepository?
    private var client: UbusClient?
    private let transportFactory: (@MainActor (NormalizedAddress, String?) -> any UbusTransport)?
    private let logoutCredentialCleanup: (() -> Bool)?
    private var uiTestCertificatePin: String?
    private var autoLoginPasswordPendingCertificateTrust = false
    private var certificateTrustAcceptanceInProgress = false
    private var previousCPU: CPUStats?
    private var sampler = ThroughputSampler()
    private var interfaceSamplers: [String: MonitorInterfaceSampler] = [:]
    private var monitorGeneration = 0
    private var lastCircle6Poll: Date?

    func pollMonitor() async {
        guard let repository else { return }
        let generation = monitorGeneration
        do {
            let (info, stats, devices) = try await repository.monitor()
            guard generation == monitorGeneration else { return }
            monitorInfo = info
            monitorError = nil
            let cpuPercent = stats?.cpu.flatMap { cpu in previousCPU.map { Self.cpuPercent($0, cpu) } }
            monitorHistory.append(MonitorPoint(cpu: cpuPercent, rx: 0, tx: 0))
            previousCPU = stats?.cpu
            monitorStats = stats
            let now = Date()
            let (rx, tx) = sampler.update(devices: devices, wanDevice: overview?.wanDevice, now: now)
            if !monitorHistory.isEmpty { monitorHistory[monitorHistory.count - 1] = MonitorPoint(cpu: cpuPercent, rx: rx, tx: tx) }
            if monitorHistory.count > 60 { monitorHistory.removeFirst(monitorHistory.count - 60) }
            monitorInterfaceNames = devices.keys.sorted()
            monitorTrafficByInterface = monitorTrafficByInterface.filter { devices[$0.key] != nil }
            monitorCurrentTrafficByInterface = monitorCurrentTrafficByInterface.filter { devices[$0.key] != nil }
            interfaceSamplers = interfaceSamplers.filter { devices[$0.key] != nil }
            for name in monitorInterfaceNames {
                var interfaceSampler = interfaceSamplers[name] ?? MonitorInterfaceSampler()
                interfaceSampler.update(entry: devices[name], now: now)
                interfaceSamplers[name] = interfaceSampler
                monitorTrafficByInterface[name] = interfaceSampler.history
                if let current = interfaceSampler.current {
                    monitorCurrentTrafficByInterface[name] = current
                } else {
                    monitorCurrentTrafficByInterface.removeValue(forKey: name)
                }
            }
            if lastCircle6Poll.map({ now.timeIntervalSince($0) >= 15 }) ?? true {
                await pollCircle6(repository, generation: generation, now: now)
            }
        } catch {
            guard generation == monitorGeneration else { return }
            monitorCurrentTrafficByInterface = [:]
            for name in interfaceSamplers.keys { interfaceSamplers[name]?.discardCurrentRate() }
            monitorError = Failure(error, fallback: "app.monitor_refresh_error")
        }
    }

    private func pollCircle6(_ repository: RouterRepository, generation: Int, now: Date) async {
        lastCircle6Poll = now
        do {
            let data = try await repository.circle6()
            guard generation == monitorGeneration else { return }
            circle6Data = data
            circle6Failure = nil
        } catch {
            guard generation == monitorGeneration else { return }
            circle6Data = nil
            circle6Failure = Failure(error, fallback: "monitor.dns_status_unavailable")
        }
    }

    /// Called when Monitor appears: a sample from before a pause must not become a rate or a CPU delta.
    func resetMonitorSamples() {
        monitorGeneration += 1
        previousCPU = nil
        sampler = ThroughputSampler()
        interfaceSamplers = [:]
        lastCircle6Poll = nil
        monitorHistory = []
        monitorTrafficByInterface = [:]
        monitorCurrentTrafficByInterface = [:]
        monitorInterfaceNames = []
        monitorInfo = nil
        monitorStats = nil
        monitorError = nil
        circle6Data = nil
        circle6Failure = nil
    }

    func loadStorage() async {
        guard let repository else { return }
        do {
            let (points, enriched) = try await repository.storage()
            if let mounts = enriched?.mounts { storageMounts = mounts }
            else { storageMounts = (points?.result ?? []).filter { !["/", "/rom", "/tmp", "/dev", "/overlay"].contains($0.mount) }.map { StorageReply.Mount(device: $0.device, mount: $0.mount, fstype: nil, ro: nil, usb: nil, vendor: nil, model: nil, total: $0.size, used: ($0.size ?? 0) - ($0.avail ?? $0.free ?? 0), avail: $0.avail ?? $0.free) } }
            storageMessage = points == nil && enriched == nil ? Failure(.storageUnavailable, key: "app.storage_unavailable") : nil
        } catch { storageMessage = Failure(error, fallback: "app.storage_error") }
    }

    func loadNetworkPorts() async {
        guard let repository else { return }
        networkDevicesMessage = nil
        do {
            networkDevices = try await repository.networkDevices()
        } catch {
            networkDevices = nil
            networkDevicesMessage = Failure(error, fallback: "network.load_error")
        }
    }

    func loadTunnelConfig(_ id: String) async {
        guard let repository else { return }
        tunnelConfigFailure = nil
        do {
            tunnelConfig = try await repository.tunnelConfig(id).tunnels?.first
        } catch {
            tunnelConfig = nil
            tunnelConfigFailure = Failure(error, fallback: "tunnel.unavailable")
        }
    }

    func createBackup() async throws -> Data {
        guard !options.demo else { throw UbusError.methodNotAllowed("backup unavailable in demo mode") }
        guard let repository else { throw UbusError.disconnected }
        return try await repository.backup()
    }

    func loadConnTop() async {
        guard let repository else { return }
        connTopFailure = nil
        do {
            connTopData = try await repository.connTop()
        } catch {
            connTopData = nil
            connTopFailure = Failure(error, fallback: "monitor.top_unavailable")
        }
    }

    nonisolated static func cpuPercent(_ old: CPUStats, _ new: CPUStats) -> Double {
        let total = new.total - old.total
        guard total > 0 else { return 0 }
        return min(100, max(0, Double(total - (new.idleTotal - old.idleTotal)) / Double(total) * 100))
    }

    init(
        options: LaunchOptions = LaunchOptions(),
        repository: RouterRepository? = nil,
        transportFactory: (@MainActor (NormalizedAddress, String?) -> any UbusTransport)? = nil,
        logoutCredentialCleanup: (() -> Bool)? = nil
    ) {
        self.options = options
        self.repository = repository
        self.transportFactory = transportFactory
        self.logoutCredentialCleanup = logoutCredentialCleanup
        grouping = options.group ?? .network
        selectedScreen = options.screen ?? (options.tunnelSettings == nil ? nil : "tunnel:\(options.tunnelSettings!)")
    }

    // MARK: Launch

    func start() async {
        if options.uiTestCertificate {
            address = "192.0.2.1"
            https = true
            allowSelfSigned = false
            phase = .loggedOut
            return
        }
        if let mockURL = options.uiTestHTTPURL {
            address = mockURL
            https = false
            username = "root"
            password = "synthetic"
            phase = .loggedOut
            return
        }
        if let mockURL = options.uiTestHTTPSURL {
            address = mockURL
            https = true
            username = "root"
            password = "synthetic"
            allowSelfSigned = false
            phase = .loggedOut
            return
        }
        if options.demo {
            address = "192.0.2.1"
            if options.tab != nil { await logIn() } else { phase = .loggedOut }
            return
        }
        guard let saved = CredentialStore.savedLogin() else {
            phase = .loggedOut
            return
        }
        address = saved.address
        https = saved.https
        if let normalized = try? AddressNormalizer.normalize(address, https: https) {
            allowSelfSigned = CredentialStore.pinnedCertificate(for: normalized.hostPort) != nil
        }
        username = saved.username
        guard let normalized = try? AddressNormalizer.normalize(address, https: https) else {
            phase = .loggedOut
            return
        }
        do {
            guard let storedPassword = try CredentialStore.password(for: saved) else {
                phase = .loggedOut
                return
            }
            password = storedPassword
            autoLoginPasswordPendingCertificateTrust = true
            connect(normalized, password: storedPassword)
            guard let client else {
                password = ""
                autoLoginPasswordPendingCertificateTrust = false
                phase = .loggedOut
                return
            }
            do {
                try await client.login()
            } catch let error as UbusError {
                loginFailure = Failure(error)
                if case .certificateTrust(let fingerprint, _) = error, allowSelfSigned {
                    pendingCertificateTrust = (normalized.hostPort, fingerprint)
                }
                if error == .wrongPassword {
                    let deleted = CredentialStore.deletePassword(for: saved)
                    if !deleted { loginFailure = Failure(.unexpected, key: "login.credentials_delete_failed") }
                }
                if pendingCertificateTrust == nil {
                    password = ""
                    autoLoginPasswordPendingCertificateTrust = false
                }
                phase = .loggedOut
                return
            } catch {
                loginFailure = Failure(.unexpected, key: "app.login_failed", raw: ErrorDiagnostic.detail(error))
                password = ""
                autoLoginPasswordPendingCertificateTrust = false
                phase = .loggedOut
                return
            }
            password = ""
            autoLoginPasswordPendingCertificateTrust = false
            phase = .ready
            await refreshOverview()
            guard phase == .ready else { return }
            await refreshControl()
        } catch {
            loginFailure = Failure(.unexpected, key: "login.password_read_failed")
            phase = .loggedOut
        }
    }

    // MARK: Login

    func logIn() async {
        loginFailure = nil
        credentialWarning = nil
        pendingCertificateTrust = nil
        let normalized: NormalizedAddress
        if options.demo {
            normalized = (try? AddressNormalizer.normalize("192.0.2.1", https: true))
                ?? NormalizedAddress(https: true, host: "192.0.2.1", port: nil, url: URL(string: "https://192.0.2.1")!)
        } else {
            do {
                normalized = try AddressNormalizer.normalize(address, https: https)
            } catch {
                loginFailure = Failure(
                    .invalidAddress, key: "error.invalid_address",
                    raw: (error as? AddressError).map { "Address validation: \($0)" }
                )
                return
            }
        }
        isBusy = true
        defer { isBusy = false }
        connect(normalized, password: password)
        guard let client else { return }
        do {
            try await client.login()
        } catch let error as UbusError {
            loginFailure = Failure(error)
            if case .certificateTrust(let fingerprint, _) = error, allowSelfSigned {
                pendingCertificateTrust = (normalized.hostPort, fingerprint)
            }
            if error == .wrongPassword && autoLoginPasswordPendingCertificateTrust {
                let saved = SavedLogin(address: address, https: normalized.https, username: username)
                if !CredentialStore.deletePassword(for: saved) {
                    loginFailure = Failure(.unexpected, key: "login.credentials_delete_failed")
                }
            }
            if autoLoginPasswordPendingCertificateTrust && pendingCertificateTrust == nil {
                password = ""
                autoLoginPasswordPendingCertificateTrust = false
            }
            return
        } catch {
            loginFailure = Failure(error, fallback: "app.login_failed")
            if autoLoginPasswordPendingCertificateTrust {
                password = ""
                autoLoginPasswordPendingCertificateTrust = false
            }
            return
        }
        if !options.demo && !options.uiTestCertificate && options.uiTestHTTPURL == nil && options.uiTestHTTPSURL == nil {
            let saveResult = CredentialStore.saveLogin(
                SavedLogin(address: address, https: normalized.https, username: username),
                password: password
            )
            credentialWarning = saveResult ? nil : Failure(.unexpected, key: "login.password_save_failed")
        }
        password = ""
        autoLoginPasswordPendingCertificateTrust = false
        phase = .ready
        selectedTab = options.tab ?? .router
        selectedNetworkSection = options.networkSection ?? selectedNetworkSection
        selectedScreen = options.screen ?? (options.tunnelSettings == nil ? nil : "tunnel:\(options.tunnelSettings!)")
        if let mac = options.detailMAC { detailPath = [mac] }
        await refreshOverview()
        guard phase == .ready else { return }
        await refreshControl()
        if options.demo { await refreshClients() }
    }

    func persistCertificateTrust(_ pendingCertificateTrust: (router: String, fingerprint: String)) {
        if options.uiTestCertificate || options.uiTestHTTPSURL != nil {
            uiTestCertificatePin = pendingCertificateTrust.fingerprint
        } else {
            CredentialStore.pinCertificate(pendingCertificateTrust.fingerprint, for: pendingCertificateTrust.router)
        }
        allowSelfSigned = true
        self.pendingCertificateTrust = nil
    }

    func cancelCertificateTrust() {
        guard !certificateTrustAcceptanceInProgress else { return }
        pendingCertificateTrust = nil
        if autoLoginPasswordPendingCertificateTrust {
            password = ""
            autoLoginPasswordPendingCertificateTrust = false
        }
    }

    func beginCertificateTrustAcceptance() {
        certificateTrustAcceptanceInProgress = true
    }

    func trustPendingCertificate(_ pendingCertificateTrust: (router: String, fingerprint: String)) async {
        defer { certificateTrustAcceptanceInProgress = false }
        guard let normalized = try? AddressNormalizer.normalize(address, https: https),
              normalized.hostPort == pendingCertificateTrust.router else {
            loginFailure = Failure(.unexpected, key: "login.password_read_failed")
            return
        }
        if password.isEmpty && !options.uiTestCertificate && options.uiTestHTTPSURL == nil {
            do {
                let matchingLogin = SavedLogin(address: address, https: normalized.https, username: username)
                guard let storedPassword = try CredentialStore.password(for: matchingLogin) else {
                    loginFailure = Failure(.unexpected, key: "login.password_read_failed")
                    return
                }
                password = storedPassword
            } catch {
                loginFailure = Failure(.unexpected, key: "login.password_read_failed")
                return
            }
        }
        persistCertificateTrust(pendingCertificateTrust)
        if (options.uiTestCertificate || options.uiTestHTTPSURL != nil) && password.isEmpty { password = "ui-test-password" }
        await logIn()
    }

    func refreshSelfSignedOption(address: String, https: Bool) {
        if options.uiTestCertificate || options.uiTestHTTPSURL != nil {
            // This mode deliberately presents the confirmation before a pin exists.
            // Keep the test-only trust state while LoginView refreshes the draft host.
            return
        }
        guard let normalized = try? AddressNormalizer.normalize(address, https: https) else {
            allowSelfSigned = false
            return
        }
        allowSelfSigned = CredentialStore.pinnedCertificate(for: normalized.hostPort) != nil
    }

    func toggleSelfSignedTrust(address: String, https: Bool) {
        if allowSelfSigned {
            allowSelfSigned = false
            guard let normalized = try? AddressNormalizer.normalize(address, https: https) else { return }
            if options.uiTestCertificate || options.uiTestHTTPSURL != nil { uiTestCertificatePin = nil }
            else { CredentialStore.removePinnedCertificate(for: normalized.hostPort) }
        } else {
            allowSelfSigned = true
        }
    }

    func logOut() {
        let credentialsDeleted = options.uiTestCertificate || options.uiTestHTTPURL != nil || options.uiTestHTTPSURL != nil
            ? true
            : (logoutCredentialCleanup?() ?? CredentialStore.deletePassword())
        client = nil
        repository = nil
        overview = nil
        clientsResult = nil
        controlData = nil
        controlFailure = nil
        controlAPIUnavailable = false
        controlAvailabilityFailure = nil
        certificateSHA256 = nil
        detailPath = []
        password = ""
        autoLoginPasswordPendingCertificateTrust = false
        credentialWarning = nil
        loginFailure = credentialsDeleted ? nil : Failure(.unexpected, key: "login.credentials_delete_failed")
        phase = .loggedOut
    }

    // MARK: Data

    func refreshOverview() async {
        guard let repository else { return }
        do {
            overview = try await repository.overview()
            overviewFailure = nil
        } catch let error as UbusError {
            handle(error, into: \.overviewFailure)
        } catch {
            overviewFailure = Failure(error, fallback: "app.overview_failed")
        }
        certificateSHA256 = client?.certificateSHA256
    }

    func refreshClients() async {
        guard let repository else { return }
        do {
            var result = try await repository.clients()
            if let bindings = controlData?.bindings, controlData?.apiInstalled == true {
                let bindingByMAC = Dictionary(uniqueKeysWithValues: bindings.map { ($0.mac.lowercased(), $0) })
                result = ClientsResult(
                    clients: result.clients.map { client in
                        let binding = bindingByMAC[client.mac]
                        let label = binding?.name.flatMap { $0 == "-" || $0.isEmpty ? nil : $0 }
                        return RouterClient(mac: client.mac, name: label ?? client.name, hasName: label == nil ? client.hasName : true,
                                     ipv4: client.ipv4, ipv6: client.ipv6, network: client.network,
                                     ssid: client.ssid, wirelessInterface: client.wirelessInterface, signal: client.signal, txRate: client.txRate,
                                     rxRate: client.rxRate, connectedSeconds: client.connectedSeconds,
                                     leaseIPv4: client.leaseIPv4, leaseExpires: client.leaseExpires,
                                     policy: binding?.policy ?? "none")
                    }, wirelessAccessPoints: result.wirelessAccessPoints, policyAvailable: true
                )
            }
            clientsResult = result
            clientsFailure = nil
        } catch let error as UbusError {
            handle(error, into: \.clientsFailure)
        } catch {
            clientsFailure = Failure(error, fallback: "app.clients_failed")
        }
    }

    func refreshControl() async {
        guard let repository else { return }
        controlLoading = true
        defer { controlLoading = false }
        do {
            let data = try await repository.controlData()
            controlData = data
            controlAPIUnavailable = !data.apiInstalled
            controlAvailabilityFailure = data.apiFailure.map(Failure.init)
            controlFailure = nil
        } catch let error as UbusError {
            controlFailure = Failure(error)
        } catch {
            controlFailure = Failure(error, fallback: "app.controls_failed")
        }
    }

    func controlUnavailableMessage(_ key: String) -> String {
        Failure(.apiUnavailable, key: key, raw: controlAvailabilityFailure?.raw).details
    }

    func bind(mac: String, policy: String, name: String? = nil) async -> Bool {
        guard let repository = controlRepository() else { return false }
        do {
            _ = try await repository.bind(mac: mac, policy: policy, name: name)
            await refreshControl()
            await refreshClients()
            return true
        } catch {
            reportControlFailure(error, fallback: "app.policy_failed")
            return false
        }
    }

    func setTunnel(_ id: String, isUp: Bool) async -> Bool {
        guard let repository = controlRepository() else { return false }
        do {
            _ = try await repository.setTunnel(id, state: isUp ? "up" : "down")
            await refreshControl()
            return true
        } catch {
            reportControlFailure(error, fallback: "app.tunnel_failed")
            return false
        }
    }

    private func controlRepository() -> RouterRepository? {
        controlFailure = nil
        guard let repository else {
            controlFailure = Failure(UbusError.disconnected)
            return nil
        }
        guard !controlAPIUnavailable else {
            controlFailure = controlAvailabilityFailure ?? Failure(.apiUnavailable, key: "error.api_unavailable")
            return nil
        }
        return repository
    }

    private func reportControlFailure(_ error: any Error, fallback key: String) {
        controlFailure = Failure(error, fallback: key)
        if controlFailure?.code == .apiUnavailable {
            controlAPIUnavailable = true
            controlAvailabilityFailure = controlFailure
        }
    }

    private func handle(_ error: UbusError, into keyPath: ReferenceWritableKeyPath<AppModel, Failure?>) {
        if case .certificateTrust(let fingerprint, _) = error,
           allowSelfSigned,
           let normalized = try? AddressNormalizer.normalize(address, https: https) {
            pendingCertificateTrust = (normalized.hostPort, fingerprint)
            loginFailure = Failure(error)
            phase = .loggedOut
            return
        }
        if error == .wrongPassword {
            // The saved password was rejected: the only case that goes back to the login screen.
            if !options.uiTestCertificate && options.uiTestHTTPURL == nil && options.uiTestHTTPSURL == nil {
                let deleted = CredentialStore.deletePassword(for: SavedLogin(address: address, https: https, username: username))
                if !deleted { loginFailure = Failure(.unexpected, key: "login.credentials_delete_failed") }
            }
            password = ""
            if loginFailure == nil { loginFailure = Failure(error) }
            phase = .loggedOut
            return
        }
        self[keyPath: keyPath] = Failure(error)
    }

    private func connect(_ address: NormalizedAddress, password: String) {
        resetMonitorSamples()
        let transport: any UbusTransport
        if let transportFactory {
            transport = transportFactory(address, address.https && allowSelfSigned
                ? CredentialStore.pinnedCertificate(for: address.hostPort)
                : nil)
        } else if options.uiTestCertificate {
            transport = CertificateChallengeTransport(pinnedSHA256: uiTestCertificatePin)
        } else if options.uiTestHTTPSURL != nil {
            transport = HTTPTransport(address: address, pinnedSHA256: uiTestCertificatePin)
        } else if options.demo {
            transport = DemoTransport()
        } else {
            if let mockURL = options.uiTestHTTPURL,
               let mockAddress = try? AddressNormalizer.normalize(mockURL, https: false) {
                transport = HTTPTransport(address: mockAddress, pinnedSHA256: nil)
            } else {
            transport = HTTPTransport(
                address: address,
                pinnedSHA256: address.https && allowSelfSigned
                    ? CredentialStore.pinnedCertificate(for: address.hostPort)
                    : nil
            )
            }
        }
        let client = UbusClient(transport: transport, username: username, password: password)
        self.client = client
        repository = RouterRepository(client: client)
        connectedTo = "\(address.https ? "https" : "http")://\(address.hostPort)"
    }
}

struct MonitorPoint: Equatable, Sendable { let cpu: Double?; let rx: Double; let tx: Double }
struct MonitorTrafficPoint: Equatable, Sendable { let rx: Double; let tx: Double }
struct MonitorInterfaceSampler {
    private var previous: (rx: Int64, tx: Int64, at: Date)?
    private(set) var history: [MonitorTrafficPoint] = []
    private(set) var current: MonitorTrafficPoint?

    mutating func update(entry: DeviceCounters.Entry?, now: Date) {
        guard let rx = entry?.statistics?.rxBytes, let tx = entry?.statistics?.txBytes else {
            previous = nil
            current = nil
            return
        }
        defer { previous = (rx, tx, now) }
        guard let old = previous,
              let rxRate = Throughput.rate(previous: old.rx, current: rx, seconds: now.timeIntervalSince(old.at)),
              let txRate = Throughput.rate(previous: old.tx, current: tx, seconds: now.timeIntervalSince(old.at)) else {
            current = nil
            return
        }
        let point = MonitorTrafficPoint(rx: rxRate, tx: txRate)
        current = point
        history.append(point)
        if history.count > 60 { history.removeFirst(history.count - 60) }
    }

    mutating func reset() {
        previous = nil
        history = []
        current = nil
    }

    mutating func discardCurrentRate() {
        previous = nil
        current = nil
    }
}
enum Throughput {
    static func rate(previous: Int64, current: Int64, seconds: Double) -> Double? {
        guard seconds > 0, seconds <= 9, current >= previous else { return nil }
        return Double(current - previous) / seconds
    }
}

/// Bytes/s of the WAN device from two consecutive `network.device status` samples. A counter reset or a stale sample yields 0, never negative.
struct ThroughputSampler {
    private var previous: (rx: Int64, tx: Int64, at: Date)?

    mutating func update(devices: [String: DeviceCounters.Entry], wanDevice: String?, now: Date) -> (rx: Double, tx: Double) {
        guard let name = wanDevice ?? (devices["wan"] != nil ? "wan" : nil),
              let rx = devices[name]?.statistics?.rxBytes, let tx = devices[name]?.statistics?.txBytes else { return (0, 0) }
        defer { previous = (rx, tx, now) }
        guard let old = previous else { return (0, 0) }
        let seconds = now.timeIntervalSince(old.at)
        return (Throughput.rate(previous: old.rx, current: rx, seconds: seconds) ?? 0,
                Throughput.rate(previous: old.tx, current: tx, seconds: seconds) ?? 0)
    }
}
