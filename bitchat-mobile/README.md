# BitChat Mobile (Android Port)

This is a **React Native** port of the [BitChat iOS application](../README.md). It is designed to bring the core features (Bluetooth Mesh + Nostr) to Android.

## Project Structure

This project was generated with a manual structure. To get it running on your machine, you need to hydrate the native Android/iOS project files.

## Prerequisites

- Node.js > 18
- JDK 17
- Android Studio & Android SDK
- Watchman (optional, recommended)

## Setup & Installation

1. **Install Dependencies**
   ```bash
   cd bitchat-mobile
   npm install
   ```

2. **Generate Native Projects (Prebuild)**
   Since this repo doesn't track the `android/` and `ios/` folders (to keep it clean), you should generate them using `react-native upgrade` or by creating a new app and copying the `src` folder.

   *Recommended method:*
   ```bash
   # Create the android/ and ios/ folders
   npx react-native upgrade
   ```

   *Alternative:* If `upgrade` fails to generate the folders, run:
   ```bash
   npx react-native init BitchatTemp
   mv BitchatTemp/android ./android
   mv BitchatTemp/ios ./ios
   rm -rf BitchatTemp
   ```

3. **Link Native Dependencies**
   Some libraries like `react-native-ble-plx` require native permissions in `AndroidManifest.xml`.

   Open `android/app/src/main/AndroidManifest.xml` and add:
   ```xml
   <uses-permission android:name="android.permission.BLUETOOTH"/>
   <uses-permission android:name="android.permission.BLUETOOTH_ADMIN"/>
   <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
   <uses-permission android:name="android.permission.BLUETOOTH_SCAN" />
   <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
   <uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />
   ```

4. **Run the App**
   ```bash
   # Start Metro Bundler
   npm start

   # Run on Android
   npm run android
   ```

## Architecture Status

| Component | Status | Notes |
|-----------|--------|-------|
| **Data Models** | ✅ Ported | `BitchatMessage` (w/ binary serialization), `BitchatPeer` |
| **Nostr** | ✅ Ported | Using `nostr-tools`, supports relays |
| **Identity** | ✅ Ported | Key generation logic |
| **Bluetooth** | ⚠️ Partial | Scanning implemented via `ble-plx`. Advertising needs native module work. |
| **UI** | ✅ Basic | Chat & Peer List screens implemented |
| **State** | ✅ Ported | Using `zustand` stores |

## TODO

- [ ] Implement robust Native Module for Bluetooth Advertising (Android `BluetoothLeAdvertiser`)
- [ ] Implement Noise Protocol handshake (requires `wasm` or JS port of Noise)
- [ ] Add Private Messaging encryption (NIP-44/17)
