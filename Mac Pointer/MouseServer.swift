import AppKit
import Combine
import CoreBluetooth

final class MouseServer: NSObject, ObservableObject, CBPeripheralManagerDelegate {
    private struct Session {
        let nonce: Data       // fresh for every connection, so old packets are useless
        let reply: Data
        var counter: UInt32 = 0
        var textBuffer = Data()
        var lastActivity = Date()
        var authenticated = false
    }

    @Published var status = "Starting…"
    let mouse = Mouse()
    private var manager: CBPeripheralManager!
    private var sessions: [UUID: Session] = [:]
    private var activity: NSObjectProtocol?
    private var wakeObservers: [NSObjectProtocol] = []
    private var sessionTimer: Timer?

    override init() {
        super.init()
        // Prevent macOS App Nap from throttling BLE responsiveness while idle (still allows system sleep)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Keep device Bluetooth connection responsive"
        )
        manager = CBPeripheralManager(delegate: self, queue: .main)
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.expireInactiveSessions()
        }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.restartAdvertising()
            }
            wakeObservers.append(observer)
        }
    }

    deinit {
        sessionTimer?.invalidate()
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        let center = NSWorkspace.shared.notificationCenter
        for observer in wakeObservers {
            center.removeObserver(observer)
        }
    }

    private func restartAdvertising() {
        guard manager.state == .poweredOn else { return }
        manager.stopAdvertising()
        manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [mouseServiceID]])
        if sessions.isEmpty {
            status = "Waiting for Device"
        }
    }

    private func expireInactiveSessions() {
        let cutoff = Date().addingTimeInterval(-20)
        let expired = sessions.filter { $0.value.lastActivity < cutoff }
        guard !expired.isEmpty else { return }
        for id in expired.keys {
            sessions.removeValue(forKey: id)
        }
        if expired.values.contains(where: { $0.authenticated }) {
            updateConnectionStatus()
        }
    }

    private func updateConnectionStatus() {
        if sessions.values.contains(where: { $0.authenticated }) {
            status = "Device Connected"
        } else {
            mouse.release()
            status = "Waiting for Device"
        }
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral.state == .poweredOn else {
            mouse.release()
            sessions = [:]
            status = "Bluetooth unavailable"
            return
        }
        let commands = CBMutableCharacteristic(
            type: mouseCharacteristicID,
            properties: [.write, .writeWithoutResponse],
            value: nil, permissions: [.writeable])
        let hello = CBMutableCharacteristic(
            type: helloCharacteristicID,
            properties: [.write, .read],
            value: nil, permissions: [.writeable, .readable])
        let service = CBMutableService(type: mouseServiceID, primary: true)
        service.characteristics = [commands, hello]
        peripheral.removeAllServices()
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard error == nil else {
            status = "Bluetooth setup failed"
            return
        }
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [mouseServiceID]])
        status = "Waiting for Device"
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard let reply = sessions[request.central.identifier]?.reply,
              request.offset <= reply.count else {
            peripheral.respond(to: request, withResult: .readNotPermitted)
            return
        }
        request.value = reply.subdata(in: request.offset..<reply.count)
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        var result = CBATTError.success
        for request in requests {
            guard let data = request.value else { continue }
            let id = request.central.identifier

            if request.characteristic.uuid == helloCharacteristicID {
                // Prove we hold the key by sealing the device's nonce with ours
                let nonce = Secure.randomNonce()
                if data.count == 16,
                   let reply = Secure.seal(data + nonce, context: Data("mac".utf8)) {
                    sessions[id] = Session(nonce: nonce, reply: reply)
                }
            } else if !accept(data, from: id) {
                result = .writeNotPermitted
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: result)
        }
    }

    /// Only packets made with our key, for this session and not seen before, get through
    private func accept(_ data: Data, from id: UUID) -> Bool {
        guard var session = sessions[id],
              let plain = Secure.open(data, context: session.nonce),
              plain.count >= 5 else { return false }
        let b = [UInt8](plain)
        let counter = b[0..<4].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard counter > session.counter else { return false }

        let command = b[4]
        session.lastActivity = Date()
        let newlyAuthenticated = !session.authenticated
        session.authenticated = true
        if command == 10 {
            guard plain.count >= 6 else { return false }
            session.counter = counter
            let flags = b[5]
            if flags & 0x01 != 0 {
                session.textBuffer = Data()
            }
            session.textBuffer.append(contentsOf: b[6...])
            if flags & 0x02 != 0 {
                let text = String(data: session.textBuffer, encoding: .utf8) ?? ""
                session.textBuffer = Data()
                sessions[id] = session
                if !text.isEmpty {
                    mouse.pasteText(text)
                }
            } else {
                sessions[id] = session
            }
            if newlyAuthenticated { updateConnectionStatus() }
            return true
        }

        guard plain.count == 9 else { return false }
        session.counter = counter
        sessions[id] = session
        if newlyAuthenticated { updateConnectionStatus() }

        let x = Int16(bitPattern: UInt16(b[5]) | UInt16(b[6]) << 8)
        let y = Int16(bitPattern: UInt16(b[7]) | UInt16(b[8]) << 8)
        mouse.handle(command: command, x: Int(x), y: Int(y))
        return true
    }
}
