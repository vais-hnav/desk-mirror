# DeskMirror

Mirror an Android phone on a Mac over local Wi-Fi. The Android companion requires no USB or wireless debugging. The first target is a Galaxy S24 Ultra running Android 13 or later.

Pair over local Wi-Fi and share a live screen with optional playback audio and Mac control.

## Check a connection

1. Build the Mac app with `./mac/build.sh` and open `dist/DeskMirror.app`. Allow local network access.
2. Build the Android companion as described below. Install your own build on your phone. Open DeskMirror, allow its notification and, on Android 17+, local network access.
3. Join the same Wi-Fi network. Scan the Mac’s QR code inside the phone app or select the nearby Mac by name and compare both codes. Confirm only when they match.
4. On the phone, optionally enable **Playback audio** and **Mac control**. Tap **Share screen** and approve sharing the entire screen. Locking the phone, choosing **Stop** on the Mac or losing the connection ends capture. The idle link can stay open while locked. Reconnecting never restarts sharing.
5. Close the Mac window. Its listener stops. Open both apps again to reconnect. If Wi-Fi drops, the phone retries only for the same Mac launch. Forget removes the stored pairing. If the other device is offline, forget it there as well.

Android requires [fresh capture permission](https://developer.android.com/media/grow/media-projection) each time. Protected screens can appear black. [Playback capture](https://developer.android.com/media/platform/av-capture) needs Android’s audio permission and the playing app’s cooperation. DeskMirror requests playback from media and games, never microphone input.

The Mac stores its identity and a hash of the phone credential in Keychain. Android stores the credential encrypted with an Android Keystore key. Anyone who can see a live QR invitation could try to pair. Keep the code private.

## Control your phone

On the phone, choose **Set up Mac control** and review Android’s Accessibility permission. For a Galaxy phone, look under **Accessibility → Installed apps → DeskMirror control**. Return to DeskMirror and turn on **Mac control** for this share. The system service stays enabled until you switch it off. A fresh share starts with control off.

Click to tap, click and drag to swipe, or use vertical scrolling. Strokes are sent when you release. Right-click or press Escape for Back. The bottom toolbar provides Back, Home and Recents. Click a supported text field before typing. Android password fields marked as such reject keyboard commands. No clipboard sync is used.

## Check the protocol

On macOS 15 or newer with Swift 6, run `./mac/test.sh`. For Android, use JDK 17 or 21, the Android SDK platform 37.0 and Build Tools 36.0.0. Set `ANDROID_HOME`, then run `cd android && ./gradlew testDebugUnitTest assembleDebug` from the repository root.

With Java and Swift available, run `./tools/check-link.sh`. This adds two loopback checks. The Java client uses the companion’s certificate check and framing against the Swift listener. A separate system TLS client independently derives the matching code. Neither uses your Keychain or phone. See the [wire format](docs/protocol.md) and [shared examples](fixtures/wire.txt).

Run `DESKMIRROR_MEDIA=1 ./tools/check-link.sh` from a logged-in Mac desktop to include a synthetic red and blue H.264 image and a stereo PCM reference. These tests read decoded pixels from an offscreen renderer and samples from an offline audio engine. They do not test Galaxy hardware.
