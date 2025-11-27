import { SimplePool, Filter, Event } from 'nostr-tools';
import { IdentityService } from './IdentityService';

export class NostrService {
    private pool: SimplePool;
    private relays: string[] = [
        'wss://relay.damus.io',
        'wss://relay.primal.net',
        'wss://nos.lol'
    ];

    constructor() {
        this.pool = new SimplePool();
    }

    async connect() {
        // SimplePool handles connection automatically when subscribing/publishing
        console.log('Nostr Service initialized with relays:', this.relays);
    }

    subscribeToGlobal(callback: (event: Event) => void) {
        const filter: Filter = {
            kinds: [1],
            limit: 50
        };

        const sub = this.pool.subscribeMany(this.relays, [filter], {
            onevent(event) {
                callback(event);
            },
        });

        return sub;
    }

    async publishNote(content: string) {
        const identity = IdentityService.getInstance();
        const sk = identity.getPrivateKeyBytes();

        if (!sk) {
            throw new Error("No identity available");
        }

        // Note: Actual signing logic needs finalizeEvent from nostr-tools
        // This is a simplified placeholder as finalizeEvent requires 'verifiable-event' structure
        /*
        const event = finalizeEvent({
            kind: 1,
            created_at: Math.floor(Date.now() / 1000),
            tags: [],
            content: content,
        }, sk);

        await Promise.any(this.pool.publish(this.relays, event));
        */
        console.log("Publishing to Nostr (Stubbed):", content);
    }

    close() {
        this.pool.close(this.relays);
    }
}
