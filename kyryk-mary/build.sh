#!/usr/bin/env bash
# Keep the existing WebView, recorded audio, progress storage and Android resources.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base=Kyryk_Mary_v25.apk
url=https://raw.githubusercontent.com/justwelldone29-cmd/dark-fantasy-3d/a89682156d7ab67a9c4b4452ae28cdf16609efc1
curl --fail --location --retry 3 "$url/$base" -o "$tmp/$base"
echo "3d06a8799c8723d440247448893bdc0bc088ce77e7de7b648967434b12fad11e  $tmp/$base" | sha256sum -c -
unzip -q "$tmp/$base" assets/index.html assets/app.js assets/icon.png -d "$tmp"
patch --batch --fuzz=0 -d "$tmp" -p1 < home.patch
cp home.css "$tmp/assets/"
node --check "$tmp/assets/app.js"
(
  cd "$tmp"
  mkdir -p res/drawable-nodpi-v4
  cp assets/icon.png res/drawable-nodpi-v4/kyryk_mary.png
  zip -q "$base" assets/index.html assets/app.js assets/home.css res/drawable-nodpi-v4/kyryk_mary.png
)
cp Streak.java Test.java integrate.py streak.js night.webp day.webp "$tmp/"
(
  cd "$tmp"
  curl -fsSL --retry 3 https://github.com/iBotPeaches/Apktool/releases/download/v2.11.1/apktool_2.11.1.jar -o apktool.jar
  echo "56d59c524fc764263ba8d345754d8daf55b1887818b15cd3b594f555d249e2db  apktool.jar" | sha256sum -c -
  java -jar apktool.jar d -p fw "$base" -o clean
  python3 integrate.py
  node --check clean/assets/app.js
  android=$(find "$ANDROID_HOME/platforms" -name android.jar | sort -V | tail -1)
  mkdir classes dex tests
  javac --release 8 -cp "$android" -d classes Streak.java
  javac --release 8 -cp "$android:classes" -d tests Test.java
  java -ea -cp "$android:classes:tests" com.kyrykmry.learn.Test
  d8 --min-api 24 --lib "$android" --output dex classes/com/kyrykmry/learn/*.class
  java -jar apktool.jar b -p fw clean -o new.apk
  cp dex/classes.dex classes2.dex
  zip -q new.apk classes2.dex
  zipalign -f 4 new.apk aligned.apk
)
# Use an ephemeral debug certificate on hosted runners.
keytool -genkeypair -keystore "$tmp/debug.p12" -storepass android -alias debug \
  -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=Kyryk Mary CI Debug"
out=Kyryk_Mary_home_debug.apk
apksigner sign --ks "$tmp/debug.p12" --ks-pass pass:android --out "$out" "$tmp/aligned.apk"
apksigner verify --verbose "$out"
zipalign -c 4 "$out"
unzip -tq "$out"
