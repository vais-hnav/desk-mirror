# DeskMirror

Mirror an Android phone on a Mac over local Wi-Fi. The Android companion requires no USB or wireless debugging. The first target is a Galaxy S24 Ultra running Android 13 or later.

This first phase defines how both apps read and reject messages. See the [wire format](docs/protocol.md) and [shared examples](fixtures/wire.txt). The apps are under development.

## Check the protocol

On macOS 15 or newer with Swift 6, run `./mac/test.sh`. For Android, use JDK 17 or 21, the Android SDK platform 37.0 and Build Tools 36.0.0. Set `ANDROID_HOME`, then run `cd android && ./gradlew testDebugUnitTest assembleDebug` from the repository root.
