import { Buffer } from 'buffer';

export enum DeliveryStatus {
    Sending = 'sending',
    Sent = 'sent',
    Delivered = 'delivered',
    Failed = 'failed'
}

export class BitchatMessage {
    id: string;
    sender: string;
    content: string;
    timestamp: Date;
    isRelay: boolean;
    originalSender?: string;
    isPrivate: boolean;
    recipientNickname?: string;
    senderPeerID?: string;
    mentions?: string[];
    deliveryStatus?: DeliveryStatus;

    constructor(
        id: string | null = null,
        sender: string,
        content: string,
        timestamp: Date,
        isRelay: boolean,
        originalSender: string | null = null,
        isPrivate: boolean = false,
        recipientNickname: string | null = null,
        senderPeerID: string | null = null,
        mentions: string[] | null = null,
        deliveryStatus: DeliveryStatus | null = null
    ) {
        this.id = id || Math.random().toString(36).substr(2, 9); // Simple UUID fallback
        this.sender = sender;
        this.content = content;
        this.timestamp = timestamp;
        this.isRelay = isRelay;
        this.originalSender = originalSender || undefined;
        this.isPrivate = isPrivate;
        this.recipientNickname = recipientNickname || undefined;
        this.senderPeerID = senderPeerID || undefined;
        this.mentions = mentions || undefined;
        this.deliveryStatus = deliveryStatus || (isPrivate ? DeliveryStatus.Sending : undefined);
    }

    // Binary encoding/decoding logic (Port of toBinaryPayload / init(data))
    toBinaryPayload(): Uint8Array {
        // Implementation mirroring Swift's toBinaryPayload
        // Note: JS numbers are doubles, need care with Int64 timestamp
        const parts: number[] = [];

        // Flags
        let flags = 0;
        if (this.isRelay) flags |= 0x01;
        if (this.isPrivate) flags |= 0x02;
        if (this.originalSender) flags |= 0x04;
        if (this.recipientNickname) flags |= 0x08;
        if (this.senderPeerID) flags |= 0x10;
        if (this.mentions && this.mentions.length > 0) flags |= 0x20;
        parts.push(flags);

        // Timestamp (8 bytes big-endian millis)
        const timestampMillis = BigInt(this.timestamp.getTime());
        for (let i = 7; i >= 0; i--) {
            parts.push(Number((timestampMillis >> BigInt(i * 8)) & BigInt(0xFF)));
        }

        const encoder = new TextEncoder();

        // ID
        const idBytes = encoder.encode(this.id);
        parts.push(Math.min(idBytes.length, 255));
        parts.push(...idBytes.slice(0, 255));

        // Sender
        const senderBytes = encoder.encode(this.sender);
        parts.push(Math.min(senderBytes.length, 255));
        parts.push(...senderBytes.slice(0, 255));

        // Content (2 bytes length)
        const contentBytes = encoder.encode(this.content);
        const contentLength = Math.min(contentBytes.length, 65535);
        parts.push((contentLength >> 8) & 0xFF);
        parts.push(contentLength & 0xFF);
        parts.push(...contentBytes.slice(0, contentLength));

        // Optional fields
        if (this.originalSender) {
            const b = encoder.encode(this.originalSender);
            parts.push(Math.min(b.length, 255));
            parts.push(...b.slice(0, 255));
        }

        if (this.recipientNickname) {
            const b = encoder.encode(this.recipientNickname);
            parts.push(Math.min(b.length, 255));
            parts.push(...b.slice(0, 255));
        }

        if (this.senderPeerID) {
            const b = encoder.encode(this.senderPeerID);
            parts.push(Math.min(b.length, 255));
            parts.push(...b.slice(0, 255));
        }

        if (this.mentions) {
            parts.push(Math.min(this.mentions.length, 255));
            for (const mention of this.mentions.slice(0, 255)) {
                const b = encoder.encode(mention);
                parts.push(Math.min(b.length, 255));
                parts.push(...b.slice(0, 255));
            }
        }

        return new Uint8Array(parts);
    }

    static fromBinaryPayload(data: Uint8Array): BitchatMessage | null {
        if (data.length < 13) return null;

        let offset = 0;

        // Flags
        const flags = data[offset++];
        const isRelay = (flags & 0x01) !== 0;
        const isPrivate = (flags & 0x02) !== 0;
        const hasOriginalSender = (flags & 0x04) !== 0;
        const hasRecipientNickname = (flags & 0x08) !== 0;
        const hasSenderPeerID = (flags & 0x10) !== 0;
        const hasMentions = (flags & 0x20) !== 0;

        // Timestamp
        let timestampMillis = BigInt(0);
        for (let i = 0; i < 8; i++) {
            timestampMillis = (timestampMillis << BigInt(8)) | BigInt(data[offset++]);
        }
        const timestamp = new Date(Number(timestampMillis));

        const decoder = new TextDecoder();

        // ID
        const idLen = data[offset++];
        const id = decoder.decode(data.slice(offset, offset + idLen));
        offset += idLen;

        // Sender
        const senderLen = data[offset++];
        const sender = decoder.decode(data.slice(offset, offset + senderLen));
        offset += senderLen;

        // Content
        const contentLen = (data[offset] << 8) | data[offset + 1];
        offset += 2;
        const content = decoder.decode(data.slice(offset, offset + contentLen));
        offset += contentLen;

        // Optional
        let originalSender: string | undefined;
        if (hasOriginalSender && offset < data.length) {
            const len = data[offset++];
            originalSender = decoder.decode(data.slice(offset, offset + len));
            offset += len;
        }

        let recipientNickname: string | undefined;
        if (hasRecipientNickname && offset < data.length) {
            const len = data[offset++];
            recipientNickname = decoder.decode(data.slice(offset, offset + len));
            offset += len;
        }

        let senderPeerID: string | undefined;
        if (hasSenderPeerID && offset < data.length) {
            const len = data[offset++];
            senderPeerID = decoder.decode(data.slice(offset, offset + len));
            offset += len;
        }

        let mentions: string[] | undefined;
        if (hasMentions && offset < data.length) {
            const count = data[offset++];
            mentions = [];
            for (let i = 0; i < count; i++) {
                if (offset >= data.length) break;
                const len = data[offset++];
                if (offset + len <= data.length) {
                    mentions.push(decoder.decode(data.slice(offset, offset + len)));
                    offset += len;
                }
            }
        }

        return new BitchatMessage(id, sender, content, timestamp, isRelay, originalSender, isPrivate, recipientNickname, senderPeerID, mentions);
    }
}
