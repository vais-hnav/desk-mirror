# DeskMirror

See and control your Android phone in a Mac window over local Wi-Fi. DeskMirror pairs one Mac with one phone. It uses Android’s screen sharing and Accessibility APIs. It needs no USB debugging, wireless debugging, online account or relay server.

The first hardware target is the Samsung Galaxy S24 Ultra. The companion targets **Android 13 or later** and the Mac app requires **macOS 15 or later**. Physical phone testing is still pending. This version has no iPhone companion.

## Get the two apps

From a checkout on your Mac, install the Apple command line tools with Swift 6, JDK 21, the Android SDK platform 37.0 and Build Tools 36.0.0. Set `JAVA_HOME` and `ANDROID_HOME` and put the JDK tools on your path. Accept the Android SDK licenses for your installation. Run these commands from the repository root.

```sh
./mac/build.sh
./android/package.sh
```

- Open **`dist/DeskMirror.app`** on the Mac that built it. This is a local, ad hoc signed build for that Mac’s CPU. It has no Developer ID notarization.
- Transfer **`dist/DeskMirror.apk`** privately to your phone, open it in My Files and review Android’s install prompts. Install only a build you trust. Device policy or [Samsung Auto Blocker](https://www.samsung.com/us/support/answer/ANS10003636/) can prevent installation.
- Keep the private **`.signing/`** folder with your local project. The Android packaging script creates a signing identity there on first use and reuses it for updates. Back it up securely. Never share it or commit it. The APK and Mac app are excluded from Git.

## First connection

1. Connect the phone and Mac to the same trusted Wi-Fi. Use a private IPv4 network that allows devices to talk to each other. Guest networks with client isolation can block the connection.
2. Open both apps. Allow the Mac’s local network request. On Android, allow the ongoing notification and, on Android 17 or later, local network access.
3. On the phone, tap **Scan Mac QR code** and scan the code in the Mac app. Keep the code private. It grants pairing access and expires after two minutes. To pair without a camera, choose the Mac under **Nearby Macs** and compare all eight characters. Confirm on both devices only if they match.
4. Choose **View only** or set up control as described below. Turn on **Playback audio** if wanted. Tap **Share screen** and approve **the entire screen** in Android’s dialog. Notifications and other sensitive content can be visible on the Mac.
5. Switch to any app. Android keeps the connection visible in a notification with stop actions. Use **Stop** on the Mac to end just the share. Closing the Mac app ends the session. Open both apps again to reconnect without pairing again.

### Next time

Open DeskMirror on both devices in either order. The apps find each other and verify the saved pairing automatically. Leave the phone app in front and unlock the phone. Android’s sharing prompt opens once. Approve it to use the previous audio and control choices. To change them, cancel the prompt, adjust the switches and tap **Share screen**. A cancelled prompt, Wi-Fi recovery or unlocking after a stopped share won’t restart capture.

### Move and size the phone

The phone floats above other windows during a share. Drag the six dots, the edge of the phone, or hold **Option** while dragging anywhere on its display. In view-only mode you can also drag the picture directly. The pin toggles Always on Top. The red stop button ends sharing, while the × closes the app.

The Galaxy S24 Ultra frame uses [Samsung’s 79 × 162.3 mm body and 172.5 mm display diagonal](https://www.samsung.com/ca/business/smartphones/galaxy-s/galaxy-s24-ultra-titanium-blue-512gb-sm-s928wlbexac/). The video is unobstructed, with no added camera cutout. Physical accuracy depends on the dimensions macOS reports. A small display may require scaling down. Compare the body with your real phone without a case and use the ruler menu for a 1% adjustment if needed. **⌘0** restores calibrated size, **⌘−** and **⌘=** zoom. Other Android devices use a neutral frame matched to the screen’s shape.

### Use Split View with Chrome or another Mac app

1. Select **Split View** on the connection screen. During a share, click the split rectangle beside the phone or press **⇧⌘S**. The live picture moves into a resizable Mac window.
2. Hover over the green window button, choose **Full Screen → Left of Screen** or **Right of Screen**, then click Chrome or another available window. See [Apple’s Split View instructions](https://support.apple.com/en-mo/guide/mac-help/mchl4fbe2921/mac). To keep the desktop visible, use **Move & Resize** instead.
3. Drag the divider to adjust the space. The phone keeps its proportions and scales down to fit. The toolbar stays inside DeskMirror, clear of the picture. The size shortcuts work here too.

Click the overlapping rectangles or press **⇧⌘S** to return to the floating phone. Changing the window leaves the share running. **Stop** ends the picture and keeps the connection screen in the pane. Closing the window ends the session.

### Control your phone

On the phone, choose **Set up Mac control**. Review the system permission carefully. This lets the companion perform gestures and interact with text fields. On Galaxy phones, look under **Accessibility → Installed apps → DeskMirror control**. Android may [restrict sensitive settings](https://support.google.com/android/answer/12623953) on a locally installed app. You can mirror in view-only mode without granting Accessibility.

Return to DeskMirror and enable **Mac control**. New pairings start with control and audio off. DeskMirror remembers the choices from an approved share for this pairing and checks that permissions are still available. The Android service stays enabled until you switch it off in Settings.

| On the Mac | On the phone |
| --- | --- |
| Click, hold, or drag and release | Tap, long press, or swipe |
| Scroll vertically | Swipe through a list |
| Right-click or press Escape | Back |
| Use Back, Home or Recents in the toolbar | Navigate Android |
| Select an editable field, then type | Enter text in a supported field |

Strokes are sent when you release. Some apps ignore accessibility gestures or typing. DeskMirror rejects text entry in fields marked as passwords. There is no clipboard sync.

### Limits and privacy

Android requires [fresh permission for each screen share](https://developer.android.com/media/grow/media-projection#user-consent). Locking the phone ends sharing and control. The idle link can stay connected while locked. Protected screens can appear black. [Playback capture](https://developer.android.com/media/platform/av-capture) needs Android’s audio permission and the playing app’s cooperation. DeskMirror requests media and game playback and never opens microphone input.

The Mac stores its identity and a hash of the phone credential in Keychain. Android stores the credential encrypted with an Android Keystore key. A Wi-Fi interruption ends capture. The phone retries the link for about 90 seconds, only for the same Mac launch. Rebooting or force-stopping requires reopening the phone app. To revoke trust use **Forget**. If the other device was offline, forget the pairing there too.

If the Mac doesn’t appear, check local network permissions, Wi-Fi isolation and the Mac firewall, then use **Search again**. Discovery uses Bonjour. The QR code provides a direct address for first pairing.

## Verification

Run the following from the repository root. The first run downloads build and test dependencies. Android JVM tests use Robolectric and require no emulator or connected device.

```sh
(cd android && ./gradlew testDebugUnitTest lintDebug assembleDebug)
./mac/test.sh
DESKMIRROR_MEDIA=1 ./tools/check-link.sh
./tools/check-qr.sh
```

`check-link.sh` runs the Swift suite with real loopback TLS connections. A Java client uses the companion’s certificate check and framing against the Swift listener. A separate system TLS client independently derives the matching code. A logged-in Mac desktop is needed for the synthetic media checks. These read red and blue pixels from the H.264 renderer and stereo PCM samples from an offline audio engine. The probes use disposable identities and leave your real pairing untouched.

`check-qr.sh` renders the Mac QR component at 2× with a fixed fictional invitation. It checks for blurred module edges, then uses the companion’s ZXing scanner at 18 simulated sizes and four rotations, with padded camera rows. All 72 decodes must match the independent expected text exactly. This test reuses the Android build’s cached ZXing jar. It does not measure a real camera’s focus or exposure.

See the [verification guide](docs/verification.md), [protocol](docs/protocol.md) and [shared examples](fixtures/wire.txt). These tests cannot establish the speed or compatibility of a particular phone, Wi-Fi network or Android app.
