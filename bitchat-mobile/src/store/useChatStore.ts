import { create } from 'zustand';
import { BitchatMessage } from '../models/BitchatMessage';
import { BitchatPeer } from '../models/BitchatPeer';
import { NostrService } from '../services/NostrService';
import { MeshService } from '../services/MeshService';

interface ChatState {
    messages: BitchatMessage[];
    peers: BitchatPeer[];

    // Services
    nostrService: NostrService;
    meshService: MeshService;

    // Actions
    addMessage: (msg: BitchatMessage) => void;
    addPeer: (peer: BitchatPeer) => void;
    initServices: () => Promise<void>;
}

export const useChatStore = create<ChatState>((set, get) => ({
    messages: [],
    peers: [],
    nostrService: new NostrService(),
    meshService: new MeshService(),

    addMessage: (msg: BitchatMessage) => set((state) => ({
        messages: [...state.messages, msg].sort((a, b) => a.timestamp.getTime() - b.timestamp.getTime())
    })),

    addPeer: (peer: BitchatPeer) => set((state) => {
        // Dedup peers by ID
        const others = state.peers.filter(p => p.peerID !== peer.peerID);
        return { peers: [...others, peer] };
    }),

    initServices: async () => {
        const { nostrService, meshService } = get();
        await nostrService.connect();
        await meshService.init();

        // Subscribe to Nostr
        nostrService.subscribeToGlobal((event) => {
            const msg = new BitchatMessage(
                event.id,
                event.pubkey, // sender
                event.content,
                new Date(event.created_at * 1000),
                false // isRelay
            );
            get().addMessage(msg);
        });

        // Mock discovering a peer
        meshService.on('deviceDiscovered', (id: string) => {
             // In real app, we'd handshake and get info.
             // Here we stub
        });
    }
}));
