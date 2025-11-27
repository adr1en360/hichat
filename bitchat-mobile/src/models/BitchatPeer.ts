export enum ConnectionState {
    BluetoothConnected = 'bluetoothConnected',
    MeshReachable = 'meshReachable',
    NostrAvailable = 'nostrAvailable',
    Offline = 'offline'
}

export interface FavoriteRelationship {
    isFavorite: boolean;
    isMutual: boolean;
    theyFavoritedUs: boolean;
}

export class BitchatPeer {
    peerID: string; // Hex string
    noisePublicKey: string; // Hex string or base64
    nickname: string;
    lastSeen: Date;
    isConnected: boolean;
    isReachable: boolean;

    favoriteStatus?: FavoriteRelationship;
    nostrPublicKey?: string;

    constructor(
        peerID: string,
        noisePublicKey: string,
        nickname: string,
        lastSeen: Date = new Date(),
        isConnected: boolean = false,
        isReachable: boolean = false
    ) {
        this.peerID = peerID;
        this.noisePublicKey = noisePublicKey;
        this.nickname = nickname;
        this.lastSeen = lastSeen;
        this.isConnected = isConnected;
        this.isReachable = isReachable;
    }

    get connectionState(): ConnectionState {
        if (this.isConnected) {
            return ConnectionState.BluetoothConnected;
        } else if (this.isReachable) {
            return ConnectionState.MeshReachable;
        } else if (this.favoriteStatus?.isMutual) {
            return ConnectionState.NostrAvailable;
        } else {
            return ConnectionState.Offline;
        }
    }

    get displayName(): string {
        return this.nickname || this.peerID.substring(0, 8);
    }

    get statusIcon(): string {
        switch (this.connectionState) {
            case ConnectionState.BluetoothConnected:
                return "📻";
            case ConnectionState.MeshReachable:
                return "📡";
            case ConnectionState.NostrAvailable:
                return "🌐";
            case ConnectionState.Offline:
                if (this.favoriteStatus?.theyFavoritedUs && !this.favoriteStatus.isFavorite) {
                    return "🌙";
                }
                return "";
            default:
                return "";
        }
    }
}
