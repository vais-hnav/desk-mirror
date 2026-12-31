#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to your Android SDK}"
sdk="$ANDROID_HOME/build-tools/36.0.0"
out="../dist"
secrets="../.signing"
key="$secrets/phone.p12"
pass="$secrets/password"

./gradlew --console=plain :app:assembleRelease "$@"
mkdir -p "$out"
# Keep the signing identity across builds so the next APK can update this one.
# Never replace a partial or existing identity.
(
    umask 077
    if [[ ! -e "$secrets" ]]; then
        mkdir "$secrets"
        openssl rand -hex 32 > "$pass"
        keytool -genkeypair -keystore "$key" -storetype PKCS12 -storepass:file "$pass" \
            -alias phone -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=DeskMirror Local Build"
    fi
    if [[ ! -s "$pass" || ! -s "$key" ]]; then
        echo 'Incomplete signing identity. Restore your original .signing folder before building.' >&2
        exit 1
    fi
)
unsigned=app/build/outputs/apk/release/app-release-unsigned.apk
aligned=app/build/desk-mirror-aligned.apk
signed=app/build/desk-mirror-signed.apk
"$sdk/zipalign" -P 16 -f 4 "$unsigned" "$aligned"
"$sdk/apksigner" sign --ks "$key" --ks-key-alias phone --ks-pass "file:$pass" \
    --v4-signing-enabled false --out "$signed" "$aligned"
"$sdk/apksigner" verify --verbose "$signed"
"$sdk/zipalign" -P 16 -c 4 "$signed"
install -m 644 "$signed" "$out/DeskMirror.apk"
printf 'Built %s/DeskMirror.apk\n' "$out"
