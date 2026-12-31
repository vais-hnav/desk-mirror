# DeskMirror

Mirror an Android phone on a Mac over local Wi-Fi. The Android companion requires no USB or wireless debugging. The first target is a Galaxy S24 Ultra running Android 13 or later.

Both apps can pair over local Wi-Fi and maintain an idle connection. Screen capture and control are still under development.

## Check a connection

1. Build the Mac app with `./mac/build.sh` and open `dist/DeskMirror.app`. Allow local network access.
2. Build the Android companion as described below. Install your own build on your phone. Open DeskMirror, allow its notification and, on Android 17+, local network access.
3. Join the same Wi-Fi network. Scan the Mac’s QR code inside the phone app or select the nearby Mac by name and compare both codes. Confirm only when they match.
4. Close the Mac window. Its listener stops. Open both apps again to reconnect. If Wi-Fi drops, the phone retries only for the same Mac launch. Forget removes the stored pairing. If the other device is offline, forget it there as well.

The Mac stores its identity and a hash of the phone credential in Keychain. Android stores the credential encrypted with an Android Keystore key. Anyone who can see a live QR invitation could try to pair. Keep the code private.

## Check the protocol

On macOS 15 or newer with Swift 6, run `./mac/test.sh`. For Android, use JDK 17 or 21, the Android SDK platform 37.0 and Build Tools 36.0.0. Set `ANDROID_HOME`, then run `cd android && ./gradlew testDebugUnitTest assembleDebug` from the repository root.

With Java and Swift available, run `./tools/check-link.sh`. This adds two loopback checks. The Java client uses the companion’s certificate check and framing against the Swift listener. A separate system TLS client independently derives the matching code. Neither uses your Keychain or phone. See the [wire format](docs/protocol.md) and [shared examples](fixtures/wire.txt).
