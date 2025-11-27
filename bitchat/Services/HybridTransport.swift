import Foundation
import Combine
import BitLogger
import CoreBluetooth

/// HybridTransport integrates multiple underlying transports (BLE, WiFi, etc.) into a unified mesh interface.
/// It uses a shared `MeshTopologyTracker` to route messages optimally.
final class HybridTransport: Transport {

    // MARK: - Properties

    private let queue = DispatchQueue(label: "mesh.hybrid", attributes: .concurrent)
    private let topologyTracker = MeshTopologyTracker()

    // Sub-transports
    private let bleService: BLEService
    private let wifiService: WiFiService

    // Delegates
    weak var delegate: BitchatDelegate? {
        didSet {
            bleService.delegate = delegate
            wifiService.delegate = delegate
        }
    }

    weak var peerEventsDelegate: TransportPeerEventsDelegate? {
        didSet {
            bleService.peerEventsDelegate = peerEventsDelegate
            // WiFiService doesn't have peerEventsDelegate yet, need to wire up if added
        }
    }

    // Snapshot merging
    private let peerSnapshotSubject = PassthroughSubject<[TransportPeerSnapshot], Never>()
    var peerSnapshotPublisher: AnyPublisher<[TransportPeerSnapshot], Never> {
        peerSnapshotSubject.eraseToAnyPublisher()
    }

    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization

    init(
        keychain: KeychainManagerProtocol,
        idBridge: NostrIdentityBridge,
        identityManager: SecureIdentityStateManagerProtocol
    ) {
        // Initialize sub-transports with shared topology tracker
        self.bleService = BLEService(
            keychain: keychain,
            idBridge: idBridge,
            identityManager: identityManager,
            topologyTracker: topologyTracker
        )

        // Ensure myPeerID is available from BLE service (source of truth for identity)
        let myPeerID = bleService.myPeerID
        self.wifiService = WiFiService(myPeerID: myPeerID, topologyTracker: topologyTracker)

        setupSnapshotMerging()
    }

    private func setupSnapshotMerging() {
        // Merge snapshots from BLE and WiFi (when WiFi supports it)
        // For now, just forward BLE snapshots as primary source,
        // effectively treating WiFi peers as part of the mesh view managed mostly by BLE service logic for now
        // TODO: Merge WiFi peer lists properly
        bleService.peerSnapshotPublisher
            .sink { [weak self] snapshots in
                self?.peerSnapshotSubject.send(snapshots)
            }
            .store(in: &cancellables)
    }

    // MARK: - Transport Protocol Conformance

    var myPeerID: PeerID {
        bleService.myPeerID
    }

    var myNickname: String {
        bleService.myNickname
    }

    func setNickname(_ nickname: String) {
        bleService.setNickname(nickname)
        wifiService.setNickname(nickname)
    }

    func startServices() {
        bleService.startServices()
        wifiService.start()
    }

    func stopServices() {
        bleService.stopServices()
        wifiService.stop()
    }

    func emergencyDisconnectAll() {
        bleService.emergencyDisconnectAll()
        wifiService.stop()
        topologyTracker.reset()
    }

    // MARK: - Connectivity

    func isPeerConnected(_ peerID: PeerID) -> Bool {
        return bleService.isPeerConnected(peerID) || wifiService.isConnected(to: peerID)
    }

    func isPeerReachable(_ peerID: PeerID) -> Bool {
        // If we have a route or direct connection
        if isPeerConnected(peerID) { return true }
        return bleService.isPeerReachable(peerID) // BLE has reachability logic
    }

    func peerNickname(peerID: PeerID) -> String? {
        return bleService.peerNickname(peerID: peerID)
    }

    func getPeerNicknames() -> [PeerID: String] {
        // Merge nicknames
        return bleService.getPeerNicknames()
    }

    // MARK: - Identity & Encryption

    func getFingerprint(for peerID: PeerID) -> String? {
        bleService.getFingerprint(for: peerID)
    }

    func getNoiseSessionState(for peerID: PeerID) -> LazyHandshakeState {
        bleService.getNoiseSessionState(for: peerID)
    }

    func triggerHandshake(with peerID: PeerID) {
        bleService.triggerHandshake(with: peerID)
    }

    func getNoiseService() -> NoiseEncryptionService {
        bleService.getNoiseService()
    }

    func currentPeerSnapshots() -> [TransportPeerSnapshot] {
        let blePeers = bleService.currentPeerSnapshots()
        let wifiPeerIDs = wifiService.getPeers()

        // Merge
        var merged = blePeers

        // For every BLE peer, check if also on WiFi
        for (index, peer) in merged.enumerated() {
            if wifiService.isConnected(to: peer.peerID) {
                // If on both, it's hybrid
                merged[index].transportType = .hybrid
            }
        }

        // Add WiFi-only peers
        for wifiID in wifiPeerIDs {
            if !merged.contains(where: { $0.peerID == wifiID }) {
                // Create snapshot
                if let wifiPeer = wifiService.getPeerInfo(for: wifiID) {
                    let snapshot = TransportPeerSnapshot(
                        peerID: wifiID,
                        nickname: wifiPeer.nickname,
                        isConnected: true,
                        noisePublicKey: nil,
                        lastSeen: wifiPeer.lastSeen,
                        transportType: .wifi
                    )
                    merged.append(snapshot)
                }
            }
        }

        return merged
    }

    // MARK: - Messaging

    func sendMessage(_ content: String, mentions: [String]) {
        // Construct ONE packet to ensure same ID on both transports
        guard let packet = bleService.constructPublicPacket(content: content) else { return }

        // Send on both
        bleService.broadcastPacket(packet)
        wifiService.send(packet)
    }

    func sendMessage(_ content: String, mentions: [String], messageID: String, timestamp: Date) {
        // Construct ONE packet
        guard let packet = bleService.constructPublicPacket(content: content, timestamp: timestamp) else { return }

        // Send on both
        bleService.broadcastPacket(packet)
        wifiService.send(packet)
    }

    func sendPrivateMessage(_ content: String, to peerID: PeerID, recipientNickname: String, messageID: String) {
        // Construct ONE packet
        guard let packet = bleService.constructPrivatePacket(content: content, to: peerID, messageID: messageID) else {
            // Fallback if encryption fails (which shouldn't happen if session exists)
            // But if construct fails, we can't send anyway.
            // If session doesn't exist, we need to trigger handshake.
            if bleService.getNoiseSessionState(for: peerID) == .none {
                bleService.triggerHandshake(with: peerID)
            }
            return
        }

        // Prefer WiFi if connected
        if wifiService.isConnected(to: peerID) {
            wifiService.send(packet)
            // Also send via BLE for redundancy? Or just one?
            // "True hybrid" implies redundancy or best-path.
            // Let's send on both for max reliability in deadzones.
            bleService.broadcastPacket(packet)
            delegate?.didUpdateMessageDeliveryStatus(messageID, status: .sent)
        } else {
            // BLE only
            bleService.broadcastPacket(packet)
            delegate?.didUpdateMessageDeliveryStatus(messageID, status: .sent)
        }
    }

    func sendReadReceipt(_ receipt: ReadReceipt, to peerID: PeerID) {
        // Try WiFi first
        if wifiService.isConnected(to: peerID) {
            let noise = bleService.getNoiseService()
            if noise.hasEstablishedSession(with: peerID) {
                var payload = Data([NoisePayloadType.readReceipt.rawValue])
                payload.append(contentsOf: receipt.originalMessageID.utf8)

                if let encrypted = try? noise.encrypt(payload, for: peerID) {
                    let packet = BitchatPacket(
                        type: MessageType.noiseEncrypted.rawValue,
                        senderID: Data(hexString: bleService.myPeerID.id) ?? Data(),
                        recipientID: Data(hexString: peerID.id),
                        timestamp: UInt64(Date().timeIntervalSince1970 * 1000),
                        payload: encrypted,
                        signature: nil,
                        ttl: 7
                    )
                    wifiService.send(packet)
                    return
                }
            }
        }
        bleService.sendReadReceipt(receipt, to: peerID)
    }

    func sendFavoriteNotification(to peerID: PeerID, isFavorite: Bool) {
        // Logic same as sendPrivateMessage roughly
        bleService.sendFavoriteNotification(to: peerID, isFavorite: isFavorite)
    }

    func sendBroadcastAnnounce() {
        bleService.sendBroadcastAnnounce()

        // Send on WiFi
        if let packet = bleService.generateAnnouncePacket() {
            wifiService.currentAnnouncePacket = packet
            wifiService.send(packet)
        }
    }

    func sendDeliveryAck(for messageID: String, to peerID: PeerID) {
        bleService.sendDeliveryAck(for: messageID, to: peerID)
    }

    func sendFileBroadcast(_ packet: BitchatFilePacket, transferId: String) {
        bleService.sendFileBroadcast(packet, transferId: transferId)
    }

    func sendFilePrivate(_ packet: BitchatFilePacket, to peerID: PeerID, transferId: String) {
        bleService.sendFilePrivate(packet, to: peerID, transferId: transferId)
    }

    func cancelTransfer(_ transferId: String) {
        bleService.cancelTransfer(transferId)
    }

    func sendVerifyChallenge(to peerID: PeerID, noiseKeyHex: String, nonceA: Data) {
        bleService.sendVerifyChallenge(to: peerID, noiseKeyHex: noiseKeyHex, nonceA: nonceA)
    }

    func sendVerifyResponse(to peerID: PeerID, noiseKeyHex: String, nonceA: Data) {
        bleService.sendVerifyResponse(to: peerID, noiseKeyHex: noiseKeyHex, nonceA: nonceA)
    }

    // MARK: - Transport Control

    func updateTransportState(wifi: Bool, bluetooth: Bool) {
        if wifi {
            wifiService.start()
        } else {
            wifiService.stop()
        }

        if bluetooth {
            bleService.startServices()
        } else {
            bleService.stopServices()
        }
    }
}
