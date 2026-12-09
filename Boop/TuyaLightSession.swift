#if canImport(ThingSmartHomeKit)
import Foundation
import Security
import ThingSmartHomeKit

@MainActor
final class TuyaLightSession: NSObject, ObservableObject, ThingSmartActivatorDelegate, ThingSmartBLEManagerDelegate, ThingSmartBLEWifiActivatorDelegate {
    struct NearbyDevice: Identifiable {
        let id: String
        let label: String
        let productID: String?
    }

    @Published private(set) var nearbyDevices: [NearbyDevice] = []
    @Published private(set) var scanningNearby = false
    private var scanTimeout: Task<Void, Never>?
    private var nearbyPairingID: String?
    private var lastNearbyStatus: String?
    private var wifiCheck: (attempt: UUID, deviceID: String, network: String)?
    private var wifiCheckTimeout: Task<Void, Never>?

    @Published private(set) var configured = false
    @Published private(set) var needsRelaunch = false
    @Published private(set) var busy = false
    @Published private(set) var readyToPair = false
    @Published private(set) var pairedID: String?
    @Published private(set) var supportsColor = false
    @Published var message: String?
    private(set) var pairedName = ""
    private static var started = false
    private static var restartRequired = false
    private let activator = ThingSmartActivator()
    private let manager = ThingSmartHomeManager()
    private var home: ThingSmartHome?
    private var device: ThingSmartDevice?
    private var token: String?
    private var preparationID: UUID?
    private var preparationTimeout: Task<Void, Never>?
    private var credentials: Credentials?

    private struct Credentials: Codable {
        let key: String
        let secret: String
        var userID = UUID().uuidString
        var password = UUID().uuidString
    }

    private static let credentialQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.boop.home.tuya",
        kSecAttrAccount as String: "sdk"
    ]

    override init() {
        super.init()
        needsRelaunch = Self.restartRequired
        var query = Self.credentialQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           let credentials = try? JSONDecoder().decode(Credentials.self, from: data) {
            start(credentials)
        }
    }

    func configure(key: String, secret: String) -> Bool {
        let updated = Credentials(key: key.trimmingCharacters(in: .whitespacesAndNewlines),
                                  secret: secret.trimmingCharacters(in: .whitespacesAndNewlines),
                                  userID: credentials?.userID ?? UUID().uuidString,
                                  password: credentials?.password ?? UUID().uuidString)
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        let status: OSStatus
        if credentials == nil {
            var query = Self.credentialQuery
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(query as CFDictionary, nil)
        } else {
            status = SecItemUpdate(Self.credentialQuery as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        }
        guard status == errSecSuccess else {
            message = "Couldn’t save SDK settings in Keychain (\(status))."
            return false
        }
        if Self.started {
            Self.restartRequired = true
            needsRelaunch = true
            readyToPair = false
            token = nil
            message = nil
        } else {
            start(updated)
            message = nil
        }
        return true
    }

    private func start(_ credentials: Credentials) {
        self.credentials = credentials
        if !Self.started {
            ThingSmartSDK.sharedInstance().start(withAppKey: credentials.key, secretKey: credentials.secret)
            Self.started = true
        }
        configured = true
    }

    func scanNearby() {
        guard !busy, !scanningNearby else { return }
        message = nil
        nearbyDevices = []
        scanningNearby = true
        let manager = ThingSmartBLEManager.sharedInstance()
        manager.delegate = self
        manager.startListening(true)
        scanTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            self.stopNearbyScan()
            if self.nearbyDevices.isEmpty {
                self.message = manager.isPoweredOn
                    ? "No compatible lights advertised over Bluetooth."
                    : "Check that Bluetooth is on and Boop has Bluetooth access."
            }
        }
    }

    private func stopNearbyScan() {
        guard scanningNearby else { return }
        scanningNearby = false
        scanTimeout?.cancel()
        scanTimeout = nil
        let manager = ThingSmartBLEManager.sharedInstance()
        manager.stopListening(false)
        manager.delegate = nil
    }

    nonisolated func didDiscoveryDevice(withDeviceInfo info: ThingBLEAdvModel) {
        Task { @MainActor in
            guard self.scanningNearby, !info.isActive, let id = info.uuid, !id.isEmpty,
                  !self.nearbyDevices.contains(where: { $0.id == id }) else { return }
            switch info.bleType {
            case ThingSmartBLETypeBLEWifi, ThingSmartBLETypeBLEWifiSecurity,
                 ThingSmartBLETypeBLEWifiPlugPlay, ThingSmartBLETypeBLEWifiPriorBLE:
                let address = (info.mac ?? "").filter(\.isHexDigit)
                let suffix = (address.isEmpty ? id : address).suffix(4).uppercased()
                self.nearbyDevices.append(NearbyDevice(id: id, label: "Nearby device · \(suffix)", productID: info.productId))
            default:
                break
            }
        }
    }

    func checkNearbyWiFi(_ candidate: NearbyDevice, network: String) {
        guard !busy, !network.isEmpty else { return }
        stopNearbyScan()
        begin()
        let attempt = UUID()
        wifiCheck = (attempt, candidate.id, network)
        message = "Asking the device which Wi-Fi networks it can see…"
        let bluetooth = ThingSmartBLEWifiActivator.sharedInstance()
        bluetooth.bleWifiDelegate = self
        wifiCheckTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(35))
            guard !Task.isCancelled, let self, self.wifiCheck?.attempt == attempt else { return }
            self.finishWiFiCheck("The device didn’t return a Wi-Fi list. It may not support this check.")
        }
        bluetooth.connectAndQueryWifiList(withUUID: candidate.id, success: {}, failure: { error in
            let code = (error as NSError?)?.code
            Task { @MainActor in
                guard self.wifiCheck?.attempt == attempt else { return }
                self.finishWiFiCheck(Self.wifiCheckFailure(code))
            }
        })
    }

    // The SDK documentation permits nil callback values, even though its header omits nullability.
    @objc(bleWifiActivator:didScanWifiList:uuid:error:)
    nonisolated func bleWifiActivator(_ activator: ThingSmartBLEWifiActivator, didScanWifiList wifiList: [Any]?,
                                       uuid deviceID: String?, error: Error?) {
        let networks = (wifiList ?? []).compactMap { entry in
            (entry as? ThingBLEWifiModel)?.ssid ?? (entry as? [String: Any])?["ssid"] as? String
        }
        let hasUnknownEntries = wifiList.map { networks.count != $0.count } ?? true
        let code = (error as NSError?)?.code
        Task { @MainActor in
            guard let check = self.wifiCheck, deviceID == nil || check.deviceID == deviceID else { return }
            if networks.contains(check.network) {
                self.finishWiFiCheck("The device can see your home Wi-Fi. This check only measures visibility.")
            } else if let code {
                self.finishWiFiCheck(Self.wifiCheckFailure(code))
            } else if hasUnknownEntries {
                self.finishWiFiCheck("The device returned a Wi-Fi list Boop couldn’t read.")
            } else {
                self.finishWiFiCheck("Your home Wi-Fi didn’t appear in the device’s scan.")
            }
        }
    }

    private static func wifiCheckFailure(_ code: Int?) -> String {
        if code == 144 {
            return "The device didn’t return its Wi-Fi list in time (144). Wi-Fi visibility is unknown."
        }
        return "Couldn’t read the device’s Wi-Fi list" + (code.map { " (\($0))." } ?? ".")
    }

    private func finishWiFiCheck(_ message: String) {
        cancelPairing()
        finish(message)
    }

    func pairNearby(_ candidate: NearbyDevice, network: String, password: String) {
        stopNearbyScan()
        if let productID = candidate.productID, !productID.isEmpty {
            prepareHome { home, _ in
                self.finish(nil)
                self.begin()
                self.message = "Sending Wi-Fi details over Bluetooth…"
                self.nearbyPairingID = candidate.id
                self.lastNearbyStatus = nil
                let activator = ThingSmartBLEWifiActivator.sharedInstance()
                activator.bleWifiDelegate = self
                activator.startConfigBLEWifiDevice(withUUID: candidate.id, homeId: home.homeId, productId: productID,
                                                  ssid: network, password: password, timeout: 100, success: {
                    Task { @MainActor in
                        guard self.nearbyPairingID == candidate.id else { return }
                        if self.lastNearbyStatus == nil {
                            self.lastNearbyStatus = "SDK confirmed Wi-Fi details were sent"
                            self.message = "Wi-Fi details sent. Waiting for the device to register…"
                        }
                    }
                }, failure: {
                    Task { @MainActor in
                        guard self.nearbyPairingID == candidate.id else { return }
                        self.cancelPairing()
                        self.finish("The SDK couldn’t send the Wi-Fi details over Bluetooth.")
                    }
                })
            }
            return
        }
        requestToken { token in
            self.begin()
            self.message = "Pairing over Bluetooth"
            self.nearbyPairingID = candidate.id
            self.lastNearbyStatus = nil
            let activator = ThingSmartBLEWifiActivator.sharedInstance()
            activator.bleWifiDelegate = self
            activator.pairDevice(withUUID: candidate.id, token: token, ssid: network, pwd: password, timeout: 100)
        }
    }

    nonisolated func bleWifiActivator(_ activator: ThingSmartBLEWifiActivator,
                                       didReceiveBLEWifiConfigDevice model: ThingSmartDeviceModel?, error: Error?) {
        Task { @MainActor in
            guard self.nearbyPairingID != nil else { return }
            self.handlePairing(model, error: error)
        }
    }

    nonisolated func bleWifiActivator(_ activator: ThingSmartBLEWifiActivator,
                                       didReceiveBLEWifiPlugPlayDevice model: ThingSmartDeviceModel?, error: Error?) {
        bleWifiActivator(activator, didReceiveBLEWifiConfigDevice: model, error: error)
    }

    nonisolated func bleWifiActivator(_ activator: ThingSmartBLEWifiActivator,
                                       didReceiveConfigMiddleStateModel state: ThingBLEConfigStateModel) {
        let id = state.uuid
        let detail = "Stage \(state.configStage), status \(state.status)"
        Task { @MainActor in
            guard self.nearbyPairingID == id else { return }
            self.lastNearbyStatus = detail
            self.message = "Pairing over Bluetooth. \(detail)."
        }
    }

    func preparePairing() {
        stopNearbyScan()
        requestToken { token in
            self.token = token
            self.readyToPair = true
        }
    }

    private func requestToken(_ useToken: @escaping (String) -> Void) {
        prepareHome { home, isCurrent in
            self.message = "Requesting a pairing token"
            self.activator.getTokenWithHomeId(home.homeId, success: { token in
                guard isCurrent() else { return }
                guard let token, !token.isEmpty else {
                    self.finish("Tuya didn’t return a pairing token.")
                    return
                }
                self.finish(nil)
                useToken(token)
            }, failure: {
                guard isCurrent() else { return }
                self.fail("Couldn’t request a pairing token", $0)
            })
        }
    }

    private func prepareHome(_ completion: @escaping (ThingSmartHome, @escaping () -> Bool) -> Void) {
        guard !busy else { return }
        begin()
        let attempt = UUID()
        preparationID = attempt
        let isCurrent = { self.preparationID == attempt }
        preparationTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self, self.preparationID == attempt else { return }
            let stage = self.message ?? "Preparing pairing"
            self.finish("\(stage) timed out. Stay on home Wi-Fi and try Prepare pairing again.")
        }
        withHome(isCurrent: isCurrent, showProgress: true) { home in
            completion(home, isCurrent)
        }
    }

    func pair(network: String, password: String) {
        guard let token else { return }
        begin()
        self.token = nil
        readyToPair = false
        activator.delegate = self
        activator.startConfigWiFi(.AP, ssid: network, password: password, token: token, timeout: 100)
    }

    func cancelPairing() {
        stopNearbyScan()
        if nearbyPairingID != nil || wifiCheck != nil {
            nearbyPairingID = nil
            wifiCheck = nil
            wifiCheckTimeout?.cancel()
            wifiCheckTimeout = nil
            let bluetooth = ThingSmartBLEWifiActivator.sharedInstance()
            bluetooth.bleWifiDelegate = nil
            bluetooth.stopDiscover()
        }
        activator.stopConfigWiFi()
        activator.delegate = nil
    }

    nonisolated func activator(_ activator: ThingSmartActivator, didReceiveDevice model: ThingSmartDeviceModel?, error: Error?) {
        Task { @MainActor in
            self.handlePairing(model, error: error)
        }
    }

    func onExit() {
        cancelPairing()
        finish(nil)
    }

    private func handlePairing(_ model: ThingSmartDeviceModel?, error: Error?) {
        let pairedOverBluetooth = nearbyPairingID != nil
        let nearbyStatus = lastNearbyStatus
        cancelPairing()
        guard let id = model?.devId, error == nil else {
            if pairedOverBluetooth, let error, (error as NSError).code == 148 {
                let detail = nearbyStatus.map { "Last setup update: \($0)." }
                    ?? "The device sent no intermediate setup update."
                finish("Bluetooth setup timed out (148). \(detail)")
                return
            }
            fail("Couldn’t pair the light", error)
            return
        }
        guard Self.dataPoint("switch_led", in: model) != nil else {
            finish("This device paired, but it did not report a supported light switch.")
            return
        }
        pairedName = model?.name ?? "Wi-Fi light"
        pairedID = id
        refresh(id: id)
    }

    func refresh(id: String) {
        begin()
        withHome { home in
            home.getDataWithSuccess({ _ in
                guard let device = ThingSmartDevice(deviceId: id) else {
                    self.finish("The paired light is unavailable.")
                    return
                }
                self.device = device
                self.supportsColor = self.colorPoint(in: device.deviceModel) != nil &&
                    Self.dataPoint("work_mode", in: device.deviceModel) != nil
                self.finish("Light loaded. Try a Wi-Fi command.")
            }, failure: { self.fail("Couldn’t refresh the light", $0) })
        }
    }

    func setPower(_ on: Bool, id: String) {
        send(id: id) { model in
            guard let power = Self.dataPoint("switch_led", in: model) else { return nil }
            return [power: on]
        }
    }

    func setColor(_ hue: Double, id: String) {
        send(id: id) { model in
            guard let power = Self.dataPoint("switch_led", in: model),
                  let mode = Self.dataPoint("work_mode", in: model),
                  let color = self.colorPoint(in: model) else { return nil }
            let value = String(format: "%04x%04x%04x", Int(hue * 359), 850, 850)
            return [power: true, mode: "colour", color: value]
        }
    }

    func setWhite(id: String) {
        send(id: id) { model in
            guard let mode = Self.dataPoint("work_mode", in: model) else { return nil }
            return [mode: "white"]
        }
    }

    private func send(id: String, payload: (ThingSmartDeviceModel) -> [String: Any]?) {
        guard !busy, let device, device.deviceModel.devId == id else {
            message = "Refresh the connection before sending a command."
            return
        }
        guard let values = payload(device.deviceModel) else {
            message = "This light doesn’t report support for that command."
            return
        }
        begin()
        device.publishDps(values, mode: ThingDevicePublishModeLocal, success: {
            self.finish("Wi-Fi command acknowledged.")
        }, failure: { self.fail("Wi-Fi command failed", $0) })
    }

    private static func dataPoint(_ code: String, in model: ThingSmartDeviceModel?) -> String? {
        model?.schemaArray?.first { $0.code == code && $0.mode != "ro" }?.dpId
    }

    private func colorPoint(in model: ThingSmartDeviceModel?) -> String? {
        for code in ["colour_data_v2", "colour_data"] {
            if let id = Self.dataPoint(code, in: model),
               let sample = model?.dps?[id] as? String,
               sample.count == 12, sample.allSatisfy(\.isHexDigit) {
                return id
            }
        }
        return nil
    }

    private func withHome(isCurrent: @escaping () -> Bool = { true }, showProgress: Bool = false,
                          _ completion: @escaping (ThingSmartHome) -> Void) {
        if let home {
            completion(home)
            return
        }
        let failure: (String, Error?) -> Void = { action, error in
            guard isCurrent() else { return }
            self.fail(action, error)
        }
        let loadHome = {
            guard isCurrent() else { return }
            if showProgress { self.message = "Loading the Boop home" }
            self.manager.getHomeList(success: { homes in
                guard isCurrent() else { return }
                if let model = homes?.first(where: { $0.name == "Boop" }) {
                    self.selectHome(model.homeId, completion: completion)
                } else {
                    if showProgress { self.message = "Creating the Boop home" }
                    self.manager.addHome(withName: "Boop", geoName: "", rooms: [],
                                         latitude: 0, longitude: 0, success: { id in
                        guard isCurrent() else { return }
                        self.selectHome(id, completion: completion)
                    }, failure: { failure("Couldn’t create the Boop home", $0) })
                }
            }, failure: { failure("Couldn’t load the Boop home", $0) })
        }

        let user = ThingSmartUser.sharedInstance()
        if user.isLogin {
            loadHome()
        } else if let credentials {
            if showProgress { message = "Signing in to Tuya" }
            user.loginOrRegister(withCountryCode: "1", uid: credentials.userID,
                                 password: credentials.password, createHome: false,
                                 success: { _ in loadHome() },
                                 failure: { failure("Couldn’t start Boop’s Tuya session", $0) })
        } else {
            finish("Enter Boop’s SDK settings first.")
        }
    }

    private func selectHome(_ id: Int64, completion: (ThingSmartHome) -> Void) {
        guard let home = ThingSmartHome(homeId: id) else {
            finish("Couldn’t open the Boop home.")
            return
        }
        self.home = home
        completion(home)
    }

    private func begin() {
        message = nil
        busy = true
    }

    private func finish(_ message: String?) {
        preparationTimeout?.cancel()
        preparationTimeout = nil
        preparationID = nil
        busy = false
        self.message = message
    }

    private func fail(_ action: String, _ error: Error?) {
        let code = error.map { " (\(($0 as NSError).code))" } ?? ""
        finish(action + code + ".")
    }
}
#endif
