import { BleManager, State, Device, BleError } from 'react-native-ble-plx';
import { Platform, PermissionsAndroid } from 'react-native';
import { EventEmitter } from 'events';

const SERVICE_UUID = 'B17C'; // Bitchat shortened UUID for example

export class MeshService extends EventEmitter {
    private manager: BleManager;
    private isScanning: boolean = false;
    private isAdvertising: boolean = false;

    constructor() {
        super();
        this.manager = new BleManager();
    }

    async init() {
        const state = await this.manager.state();
        if (state === State.PoweredOn) {
            this.startMesh();
        } else {
            const sub = this.manager.onStateChange((newState) => {
                if (newState === State.PoweredOn) {
                    this.startMesh();
                    sub.remove();
                }
            }, true);
        }
    }

    private async requestPermissions(): Promise<boolean> {
        if (Platform.OS === 'android') {
            const granted = await PermissionsAndroid.requestMultiple([
                PermissionsAndroid.PERMISSIONS.ACCESS_FINE_LOCATION,
                PermissionsAndroid.PERMISSIONS.BLUETOOTH_SCAN,
                PermissionsAndroid.PERMISSIONS.BLUETOOTH_ADVERTISE,
                PermissionsAndroid.PERMISSIONS.BLUETOOTH_CONNECT,
            ]);
            return (
                granted['android.permission.ACCESS_FINE_LOCATION'] === PermissionsAndroid.RESULTS.GRANTED &&
                granted['android.permission.BLUETOOTH_SCAN'] === PermissionsAndroid.RESULTS.GRANTED &&
                granted['android.permission.BLUETOOTH_CONNECT'] === PermissionsAndroid.RESULTS.GRANTED
            );
        }
        return true;
    }

    async startMesh() {
        const hasPerms = await this.requestPermissions();
        if (!hasPerms) {
            console.error('Bluetooth permissions denied');
            return;
        }

        this.startScanning();
        this.startAdvertising();
    }

    private startScanning() {
        if (this.isScanning) return;

        this.manager.startDeviceScan([SERVICE_UUID], null, (error: BleError | null, device: Device | null) => {
            if (error) {
                console.error('Scanning error:', error);
                return;
            }

            if (device) {
                this.handleDiscoveredDevice(device);
            }
        });
        this.isScanning = true;
        console.log('Started BLE Scanning');
    }

    private startAdvertising() {
        // react-native-ble-plx does NOT support advertising on Android out of the box generally,
        // often requiring a separate library like 'react-native-ble-peripheral' or custom native code.
        // For this port, we acknowledge this limitation and stub the interface.
        console.log('Starting BLE Advertising (Stub - Requires Native Module)');
        this.isAdvertising = true;
    }

    private handleDiscoveredDevice(device: Device) {
        console.log('Discovered Device:', device.id, device.name);
        // Connect and handshake logic would go here
        // 1. Connect
        // 2. Discover Services
        // 3. Exchange Noise Protocol Handshake
    }

    stop() {
        this.manager.stopDeviceScan();
        this.isScanning = false;
        // Stop advertising stub
        this.isAdvertising = false;
    }
}
