#!/bin/bash
set -eu
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
bt=$sdk/build-tools/34.0.0
jar=$sdk/platforms/android-34/android.jar
mkdir -p build/{classes,dex}
javac --release 8 -classpath "$jar" -d build/classes src/main/java/fr/medcast/*.java
"$bt/aapt2" compile --dir src/main/res -o build/res.zip
"$bt/aapt2" link -I "$jar" --manifest src/main/AndroidManifest.xml -o build/base.apk build/res.zip
"$bt/d8" --min-api 26 --lib "$jar" --output build/dex build/classes/fr/medcast/*.class
(cd build/dex && zip -q ../base.apk classes.dex)
"$bt/zipalign" -f 4 build/base.apk build/aligned.apk
export MEDPASS=${MEDPASS:-$(cat "$HOME/.medcast/pass")}
"$bt/apksigner" sign --ks "$HOME/.medcast/tv.jks" --ks-pass env:MEDPASS --out build/MedCastTV.apk build/aligned.apk
"$bt/apksigner" verify --verbose build/MedCastTV.apk
