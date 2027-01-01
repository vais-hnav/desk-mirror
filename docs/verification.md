# What reaches the phone?

Can the Mac send the right input to the current picture while ignoring a stale, stopped or view-only display? Run `DESKMIRROR_MEDIA=1 ./tools/check-link.sh` from a logged-in Mac desktop with Swift 6 and a JDK. After compilation it only uses loopback. It requires no device, pairing, credentials, or account.

The `screenToSocketRoundTrip` test starts the real Mac listener with a temporary identity. VideoToolbox compresses a red and blue test pattern. A Java process uses the phone's certificate check and sends this H.264 over TLS. The Mac reads colors from the display layer’s decoded pixel buffer and injects local AppKit events into the phone view. No system-wide clicks are posted. The Java peer reads the raw frames, compares them with fixed expected bytes, and then passes them through the Android input authorization code.

| Event | Independent check |
| --- | --- |
| First display, view only | A key and text are attempted. The next frame reaching Java must be Stop. |
| Control enabled, 720 × 1560 | A click a quarter of the way from the top left produces a 125 ms contact at pixel (180, 390). The peer also checks Back, Unicode text and Home. |
| Rotate during an unfinished drag | The old release and an old-generation text command produce no packet. |
| New 1560 × 720 display | A 250 ms swipe from the upper right to the lower left maps from (1169, 180) to (390, 539). |
| Authorization changes | Each received input must also be rejected against an older display, a locked phone, unavailable Accessibility and a missing target. |
| Stop and late frames | A late video frame cannot restore the window. No extra input can precede Close. |

For a negative control, changing the expected first x-coordinate in a disposable copy of `tools/StreamProbe.java` from hex `4000` to `4001` must produce an unexpected-input error. The unchanged probe must pass. The test is sensitive to a one-unit error in the transmitted coordinate even if it would round to the same Android pixel.

The narrower tests cover malformed and fragmented frames, a wrong certificate, reusing a pairing invitation, a stale launch ID, valid reconnect, and Forget. Android JVM tests model the activity and service on each Android version from 13 through 17 (API 33–37). They simulate a completed connection to check that the capture prompt waits for focus and unlock, cancellation stays cancelled and a late grant after Mac closure does nothing.

## Floating and split windows

The video test runs twice, starting with the floating phone and then a 320-point-wide window. It switches modes and back while the Java peer holds the next frame. Both views must show the same decoded red and blue pixels, keep the same renderer, and send the same input bytes after the switch.

`nativeSplitWindowDoesNotReplaceTheShare` checks the green button, macOS tiling support, 320-point, 425-point and half-screen layouts, zoom, rotation and ending a share. It simulates the window notifications without rearranging your desktop. This leaves the actual macOS Space transition and interaction with a second app for a manual check.

## Local discovery

On a trusted network, run `DESKMIRROR_BONJOUR=1 ./mac/test.sh --filter macAdvertisesOnlyWhileOpen`. This optional test advertises the app's normal Bonjour service with a disposable identity and a random credential hash. It cannot issue new pairings. A separate Network framework browser checks the version, certificate fingerprint and launch ID, then verifies that the service disappears on shutdown. This exercises the Mac’s local Bonjour stack. It cannot prove that multicast passes between devices on a particular router.

The Android tests exercise Android service records with a Wi-Fi network handle, a missing handle, mixed local and nonlocal addresses, and an incomplete update. If the socket can no longer bind to the network or the record loses its launch ID, the Mac must disappear from the selectable list.

## Physical acceptance checks

These are device checks to perform separately. No emulator or debugging is required.

1. With both apps open on one trusted Wi-Fi, try camera-free pairing. Cancel once before approving both matching codes. Verify the idle link shows no picture.
2. On the phone, enable control and approve the whole screen. In a disposable note, tap an empty field and type a sample phrase. Try a swipe, scroll, Back, Home and Recents. Rotate during a drag. Check that the release doesn’t tap the new orientation.
3. Try playback with audio you own in a capture-eligible player. Check mute and unmute on the Mac. Some players block recording.
4. Lock the phone. The picture and remote input must stop. Unlocking alone must not restart the share. Try a short Wi-Fi interruption. A reconnect must leave capture stopped.
5. Close the Mac app and confirm that the phone’s ongoing connection ends. Open both again. Confirm the pairing is reused, the saved options are shown and Android still requests sharing approval. Cancel, switch to view-only, approve again and verify that the Mac no longer controls the phone.
6. During a share, drag the floating phone beside a browser. Use **⇧⌘S** and the green button to tile DeskMirror with the browser. Move the divider, scroll the phone, type into the browser and rotate the phone. The browser should keep focus during rotation. Return to floating mode and check that the share continues. In Split View, stop sharing and confirm the connection screen stays in the same pane.
7. If testing revocation, use Forget on a disposable pairing. Pair again with the in-app QR reader and check that control and audio start off.

A passing local run does not measure Wi-Fi discovery on your router, camera focus, the Galaxy encoder, actual Accessibility actions, playback eligibility, battery behavior or end-to-end latency.
