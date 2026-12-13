#!/bin/bash
set -euo pipefail
SDK=${ANDROID_SDK_ROOT:-/downloads/android-sdk}
export JAVA_HOME=${JAVA_HOME:-$SDK/jdk-17.0.21.1+2}
export PATH=$JAVA_HOME/bin:$PATH
BT=$SDK/android-14
PLATFORM=$SDK/android-35/android.jar
ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC=$ROOT/app/src/main
OUT=$ROOT/build
rm -rf "$OUT/gen" "$OUT/classes" "$OUT/dex" "$OUT/res.zip" "$OUT/app-unsigned.apk" "$OUT/app-aligned.apk"
mkdir -p "$OUT/gen" "$OUT/classes" "$OUT/dex"

echo "[1/7] aapt2 compile resources"
"$BT/aapt2" compile --dir "$SRC/res" -o "$OUT/res.zip"

echo "[2/7] aapt2 link"
"$BT/aapt2" link -o "$OUT/app-unsigned.apk" \
  -I "$PLATFORM" \
  --manifest "$SRC/AndroidManifest.xml" \
  "$OUT/res.zip" \
  --java "$OUT/gen" \
  -A "$SRC/assets" \
  --min-sdk-version 21 --target-sdk-version 34 \
  --version-code "${VERSION_CODE:-1}" --version-name "${VERSION_NAME:-1.0}"

echo "[3/7] javac"
find "$SRC/java" "$OUT/gen" -name '*.java' > "$OUT/sources.txt"
javac -nowarn -source 8 -target 8 -Xlint:-options -bootclasspath "$PLATFORM" -d "$OUT/classes" @"$OUT/sources.txt" 2>&1 | grep -v 'bootstrap class path' || true

echo "[4/7] d8"
find "$OUT/classes" -name '*.class' > "$OUT/classes.txt"
"$BT/d8" --lib "$PLATFORM" --min-api 21 --output "$OUT/dex" @"$OUT/classes.txt"

echo "[5/7] add dex"
cp "$OUT/app-unsigned.apk" "$OUT/app-withdex.apk"
(cd "$OUT/dex" && zip -q -X "$OUT/app-withdex.apk" classes.dex)

echo "[6/7] zipalign"
"$BT/zipalign" -f -p 4 "$OUT/app-withdex.apk" "$OUT/app-aligned.apk"

echo "[7/7] sign"
KS=$ROOT/debug.keystore
if [ ! -f "$KS" ]; then
  keytool -genkeypair -keystore "$KS" -storepass android -keypass android -alias androiddebugkey \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
fi
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
  --ks-key-alias androiddebugkey --min-sdk-version 21 \
  --out "$ROOT/chess-ar.apk" "$OUT/app-aligned.apk"
"$BT/apksigner" verify --print-certs "$ROOT/chess-ar.apk" | head -5
ls -la "$ROOT/chess-ar.apk"
