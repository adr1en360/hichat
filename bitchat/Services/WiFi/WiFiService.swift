import Foundation
import Network
import Combine
import BitLogger

/// WiFiService — Local Network Transport using Bonjour and NWConnection
final class WiFiService: NSObject {

    // MARK: - Constants
    private let bonjourServiceType = "_bitchat._tcp"
    private let port = NWEndpoint.Port(rawValue: TransportConfig.wifiPort)!

    // Packet to send on new connections (Announce)
    var currentAnnouncePacket: BitchatPacket?

    // MARK: - Core State
    private var listener: NWListener?
    private var browser: NWBrowser?

    // Connections
    // We map Endpoint -> Connection
    private var connections: [NWEndpoint: NWConnection] = [:]
    // Map PeerID -> Connection (once identified)
    private var peerConnections: [PeerID: NWConnection] = [:]
    // Reverse map Connection ID -> PeerID
    private var connectionPeerIDs: [UUID: PeerID] = [:]

    // Peer Information
    private struct PeerInfo {
        let peerID: PeerID
        var nickname: String
        var isConnected: Bool
        var lastSeen: Date
        var rssi: Int? // Not real RSSI for Wi-Fi, but maybe link quality?
    }
    private var peers: [PeerID: PeerInfo] = [:]

    // Topology
    private weak var topologyTracker: MeshTopologyTracker?

    // Identity
    private let myPeerID: PeerID
    private var myNickname: String = "anon"

    // Queues
    private let queue = DispatchQueue(label: "mesh.wifi", qos: .userInitiated)
    private let collectionsQueue = DispatchQueue(label: "mesh.wifi.collections", attributes: .concurrent)

    // Delegates
    weak var delegate: BitchatDelegate?

    // Message Deduplication
    private let messageDeduplicator = MessageDeduplicator()

    // MARK: - Initialization

    init(myPeerID: PeerID, topologyTracker: MeshTopologyTracker?) {
        self.myPeerID = myPeerID
        self.topologyTracker = topologyTracker
        super.init()
    }

    func setNickname(_ nickname: String) {
        self.myNickname = nickname
        // Update TX record?
    }

    // MARK: - Lifecycle

    func start() {
        queue.async { [weak self] in
            self?.startListener()
            self?.startBrowser()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopListener()
            self?.stopBrowser()
            self?.stopAllConnections()
        }
    }

    // MARK: - Listener (Advertising)

    private func startListener() {
        do {
            let listener = try NWListener(using: .tcp, on: port)
            listener.service = NWListener.Service(name: myPeerID.id, type: bonjourServiceType)

            listener.stateUpdateHandler = { [weak self] state in
                self?.handleListenerStateChange(state)
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection, isIncoming: true)
            }

            listener.start(queue: queue)
            self.listener = listener
            SecureLogger.info("🛜 WiFi Listener started on port \(port)", category: .network)
        } catch {
            SecureLogger.error("❌ WiFi Listener failed to start: \(error)", category: .network)
        }
    }

    private func stopListener() {
        listener?.cancel()
        listener = nil
    }

    private func handleListenerStateChange(_ state: NWListener.State) {
        switch state {
        case .ready:
            SecureLogger.debug("🛜 WiFi Listener ready", category: .network)
        case .failed(let error):
            SecureLogger.error("❌ WiFi Listener failed: \(error)", category: .network)
            // Retry?
            listener?.cancel()
            listener = nil
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.startListener()
            }
        default:
            break
        }
    }

    // MARK: - Browser (Discovery)

    private func startBrowser() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true

        let browser = NWBrowser(for: .bonjour(type: bonjourServiceType, domain: nil), using: parameters)

        browser.stateUpdateHandler = { [weak self] state in
            self?.handleBrowserStateChange(state)
        }

        browser.browseResultsChangedHandler = { [weak self] results, changes in
            self?.handleBrowseResults(results, changes: changes)
        }

        browser.start(queue: queue)
        self.browser = browser
        SecureLogger.info("🛜 WiFi Browser started", category: .network)
    }

    private func stopBrowser() {
        browser?.cancel()
        browser = nil
    }

    private func handleBrowserStateChange(_ state: NWBrowser.State) {
        switch state {
        case .ready:
            SecureLogger.debug("🛜 WiFi Browser ready", category: .network)
        case .failed(let error):
            SecureLogger.error("❌ WiFi Browser failed: \(error)", category: .network)
            // Retry?
            browser?.cancel()
            browser = nil
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.startBrowser()
            }
        default:
            break
        }
    }

    private func handleBrowseResults(_ results: Set<NWBrowser.Result>, changes: Set<NWBrowser.Result.Change>) {
        for change in changes {
            switch change {
            case .added(let result):
                handleDiscoveredPeer(result)
            case .removed(let result):
                handleLostPeer(result)
            default:
                break
            }
        }
    }

    private func handleDiscoveredPeer(_ result: NWBrowser.Result) {
        // Extract PeerID from endpoint name if possible
        guard case .service(let name, _, _, _) = result.endpoint else { return }

        // Don't connect to self
        if name == myPeerID.id { return }

        SecureLogger.debug("🛜 WiFi Found peer: \(name)", category: .network)

        // Initiate connection
        let connection = NWConnection(to: result.endpoint, using: .tcp)
        handleNewConnection(connection, isIncoming: false)
    }

    private func handleLostPeer(_ result: NWBrowser.Result) {
         guard case .service(let name, _, _, _) = result.endpoint else { return }
         SecureLogger.debug("🛜 WiFi Lost peer: \(name)", category: .network)
         // Connection will likely fail and be cleaned up
    }

    // MARK: - Connection Handling

    private func handleNewConnection(_ connection: NWConnection, isIncoming: Bool) {
        connection.stateUpdateHandler = { [weak self] state in
            self?.handleConnectionStateChange(connection, state: state)
        }

        connection.start(queue: queue)

        // Identify ourselves immediately upon connection
        // We do this via dispatch async to ensure currentAnnouncePacket is populated by the upper layer
        // or we wait for connection readiness.
        queue.async { [weak self] in
            self?.sendIdentity(on: connection)
        }

        // Start reading
        receiveNextMessage(on: connection)
    }

    private func handleConnectionStateChange(_ connection: NWConnection, state: NWConnection.State) {
        switch state {
        case .ready:
            SecureLogger.debug("🛜 WiFi Connection ready: \(connection.endpoint)", category: .network)
            if let endpoint = connection.currentPath?.remoteEndpoint {
                // Keep track?
            }
        case .failed(let error):
            SecureLogger.error("❌ WiFi Connection failed: \(error)", category: .network)
            removeConnection(connection)
        case .cancelled:
            SecureLogger.debug("🛜 WiFi Connection cancelled", category: .network)
            removeConnection(connection)
        default:
            break
        }
    }

    private func removeConnection(_ connection: NWConnection) {
        // Cleanup maps
        // Find which peer this connection belongs to
        collectionsQueue.async(flags: .barrier) { [weak self] in
            guard let self = self else { return }
            // O(N) lookup but N is small
            for (peerID, conn) in self.peerConnections {
                if conn === connection {
                    self.peerConnections.removeValue(forKey: peerID)
                    if var info = self.peers[peerID] {
                        info.isConnected = false
                        self.peers[peerID] = info
                    }
                    self.topologyTracker?.removeDirectLink(between: Data(hexString: self.myPeerID.id), and: Data(hexString: peerID.id))

                    // Notify Delegate (via HybridTransport logic usually)
                    // We need a way to bubble up disconnection events
                    // But we don't want to duplicate what BLE does if hybrid.
                    // HybridTransport will handle polling/aggregating.
                }
            }
        }
    }

    private func stopAllConnections() {
        collectionsQueue.sync {
            for conn in peerConnections.values {
                conn.cancel()
            }
        }
        collectionsQueue.async(flags: .barrier) {
            self.peerConnections.removeAll()
            self.peers.removeAll()
        }
    }

    // MARK: - Protocol (Framing & Messaging)

    // Simple Length-Prefixed Framing (4 bytes length + Payload)

    private func receiveNextMessage(on connection: NWConnection) {
        // Read header (length)
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] content, context, isComplete, error in
            if let error = error {
                self?.handleConnectionError(connection, error: error)
                return
            }

            guard let content = content, content.count == 4 else {
                if isComplete {
                     self?.removeConnection(connection)
                }
                return
            }

            let length = content.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }

            // Read body
            connection.receive(minimumIncompleteLength: Int(length), maximumLength: Int(length)) { [weak self] body, context, isComplete, error in
                 if let error = error {
                    self?.handleConnectionError(connection, error: error)
                    return
                }

                if let body = body, body.count == length {
                    self?.processMessage(data: body, from: connection)
                }

                // Continue reading
                self?.receiveNextMessage(on: connection)
            }
        }
    }

    private func handleConnectionError(_ connection: NWConnection, error: NWError) {
        SecureLogger.error("🛜 WiFi Receive error: \(error)", category: .network)
        removeConnection(connection)
    }

    private func sendIdentity(on connection: NWConnection) {
        // Send the current announce packet if available
        // This acts as the handshake/identity exchange
        guard let packet = currentAnnouncePacket else { return }

        if let data = packet.toBinaryData() {
            let framed = frame(data)
            connection.send(content: framed, completion: .contentProcessed({ _ in
                SecureLogger.debug("🛜 WiFi Sent identity announce to connection", category: .network)
            }))
        }
    }

    private func processMessage(data: Data, from connection: NWConnection) {
        guard let packet = BinaryProtocol.decode(data) else { return }

        let senderID = PeerID(hexData: packet.senderID)
        let messageID = "\(senderID)-\(packet.timestamp)-\(packet.type)"

        // Deduplicate
        if messageDeduplicator.isDuplicate(messageID) {
            return
        }
        messageDeduplicator.markProcessed(messageID)

        // If this is the first time we see this peer on this connection, map it
        collectionsQueue.async(flags: .barrier) { [weak self] in
            guard let self = self else { return }

            // Connection Deduplication: if we already have a connection to this peer,
            // we should ideally keep only one.
            if let existing = self.peerConnections[senderID], existing !== connection {
                // Determine tie-breaker: prefer connection initiated by lower peerID
                // For simplicity, just update to new connection if existing is closed or prefer existing.
                // Here we just allow it for now but note it's a multi-path scenario.
            }

            if self.peerConnections[senderID] == nil {
                SecureLogger.info("🛜 WiFi Identified peer: \(senderID) on connection", category: .network)
                self.peerConnections[senderID] = connection

                self.peers[senderID] = PeerInfo(
                    peerID: senderID,
                    nickname: "Unknown", // Will be updated by Announce payload
                    isConnected: true,
                    lastSeen: Date(),
                    rssi: -50 // Fake RSSI for WiFi (strong)
                )

                self.topologyTracker?.recordDirectLink(between: Data(hexString: self.myPeerID.id), and: Data(hexString: senderID.id))
            } else {
                 // Update last seen
                 if var info = self.peers[senderID] {
                     info.lastSeen = Date()
                     self.peers[senderID] = info
                 }
            }
        }

        // Forward to delegate
        delegate?.handleReceivedPacket(packet, from: senderID)
    }

    // MARK: - Sending

    func send(_ packet: BitchatPacket) {
        guard let data = packet.toBinaryData() else { return }
        let framedData = frame(data)

        if let recipientData = packet.recipientID, let recipientID = PeerID(hexData: recipientData) {
            // Unicast
            if let connection = getBestConnection(for: recipientID) {
                connection.send(content: framedData, completion: .contentProcessed({ _ in }))
            }
        } else {
            // Broadcast
            collectionsQueue.sync {
                for connection in peerConnections.values {
                    connection.send(content: framedData, completion: .contentProcessed({ _ in }))
                }
            }
        }
    }

    private func getBestConnection(for peerID: PeerID) -> NWConnection? {
        return collectionsQueue.sync {
            return peerConnections[peerID]
        }
    }

    private func frame(_ data: Data) -> Data {
        var framed = Data()
        var length = UInt32(data.count).bigEndian
        framed.append(Data(bytes: &length, count: 4))
        framed.append(data)
        return framed
    }

    // MARK: - Public Accessors

    func isConnected(to peerID: PeerID) -> Bool {
        collectionsQueue.sync {
            peers[peerID]?.isConnected ?? false
        }
    }

    func getPeers() -> [PeerID] {
        collectionsQueue.sync {
            Array(peers.keys)
        }
    }

    // Internal helper for snapshot merging
    func getPeerInfo(for peerID: PeerID) -> PeerInfo? {
        collectionsQueue.sync {
            peers[peerID]
        }
    }
}
