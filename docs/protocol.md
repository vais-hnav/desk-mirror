# Local transport v1

The phone opens one TLS connection to the Mac. All frames have a four-byte unsigned big-endian size followed by a one-byte kind and a payload. The size counts the kind and payload, from 1 through 4,194,304 bytes. Reject unknown kinds, invalid sizes and partial frames at EOF. Numeric fields below are unsigned and big-endian unless specified.

| Kind (decimal) | Purpose | Payload |
| --- | --- | --- |
| 1, 2, 3 | First message from phone | 32-byte one-use QR secret, empty code comparison request, or 32-byte remembered credential followed by 16-byte expected Mac launch ID |
| 4, 5, 6 | Confirm, paired, ready | Empty phone confirmation, 32-byte credential from Mac, or 16-byte Mac launch identifier |
| 7–11 | Refused, ping, pong, forget, close | Empty |
| 16 | Start or replace display | 32-bit nonzero generation, 32-bit display width and height in 1…8192, one byte of flags (1 controls, 2 playback audio, 4 S24 Ultra body) |
| 17 | Video | One nonempty H.264 Annex B access unit or codec configuration |
| 18 | Playback sound | 1–2048 stereo frames at 48 kHz, interleaved little-endian signed 16-bit PCM |
| 19, 20 | Phone ended sharing, Mac requests stop | Empty |
| 21 | Phone notice | One byte in 1…4 for audio unavailable, input unavailable, capture failure or unsupported display |
| 32 | Tap or stroke | 32-bit generation, four 16-bit coordinates (start x, y and end x, y), 16-bit duration in 1…1500 ms |
| 33 | Navigation or editing | 32-bit generation and one byte for Back, Home, Recents, Delete, Return, Left, Right, Up or Down (1…9) |
| 34 | Type | 32-bit generation and 1…4096 bytes of strict UTF-8 |

Coordinates are fractions of the displayed picture, with 0 at the top or left and 65535 at the far edge. Controls must match the active display generation. A well-formed frame alone never authorizes input.

[Shared test vectors](../fixtures/wire.txt) use hexadecimal bytes. Each line contains exactly one frame or malformed candidate.

## Pairing and session lifetime

The Mac advertises `_deskmirror._tcp` with TXT values `v=1`, `pin` (SHA-256 of the certificate DER) and `run` (a random 16-byte launch ID). The QR text joins `DM1`, private IPv4 address, port, pin, run and a random 32-byte invitation with vertical bars. Binary fields use lowercase hex. Invitations expire after two minutes or successful use. No credential appears in Bonjour.

The phone establishes TLS 1.3 and checks the certificate fingerprint. A QR scan authenticates the Mac through the displayed pin. For camera-free pairing the discovery pin is provisional. The two apps display the same four-byte TLS exporter value for the label `EXPORTER-DeskMirror-v1` with no context. Both users must confirm before the Mac issues a random credential. Check all eight hex characters on both devices.

The Mac stores only the credential hash alongside its private TLS identity. A remembered phone sends the credential over the pinned connection with the expected launch ID. Once connected, Android keeps this ID only in memory. A different ID requires opening the phone app for a fresh session. The Mac pings every five seconds. Loss of contact stops the live session. Normal closure sends a final close message, and the companion stops its foreground service. A missing close message is handled through the launch ID and a bounded retry window.

The phone stores audio and control choices inside the encrypted pairing record. These flags confer no permission. A returning connection may open the system capture prompt once per user-started session while unlocked and in the foreground. The result is valid only on the connection that requested it. Neither the projection token nor the Mac launch ID is saved. A network retry cannot start a share or reopen the prompt.
