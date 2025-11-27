import { generateSecretKey, getPublicKey, nip19 } from 'nostr-tools';
import { bytesToHex, hexToBytes } from '@noble/hashes/utils';

export class IdentityService {
    private static instance: IdentityService;
    private privateKey: Uint8Array | null = null;
    private publicKey: string | null = null;

    private constructor() {}

    static getInstance(): IdentityService {
        if (!IdentityService.instance) {
            IdentityService.instance = new IdentityService();
        }
        return IdentityService.instance;
    }

    async init(): Promise<void> {
        // In a real app, load from SecureStore/Keychain
        // For now, we generate a new one if not exists or use a dummy one
        if (!this.privateKey) {
            this.generateNewIdentity();
        }
    }

    generateNewIdentity() {
        this.privateKey = generateSecretKey();
        this.publicKey = getPublicKey(this.privateKey);
        console.log('New Identity Generated:', this.publicKey);
    }

    getPublicKeyHex(): string | null {
        return this.publicKey;
    }

    getPrivateKeyBytes(): Uint8Array | null {
        return this.privateKey;
    }

    getNsec(): string | null {
        if (!this.privateKey) return null;
        return nip19.nsecEncode(this.privateKey);
    }

    getNpub(): string | null {
        if (!this.publicKey) return null;
        return nip19.npubEncode(this.publicKey);
    }
}
