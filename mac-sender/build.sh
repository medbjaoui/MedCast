#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/Med Cast.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -target "$(uname -m)-apple-macosx13.0" -O *.swift -o "$app/Contents/MacOS/MedCast"
codesign --force --deep -s - "$app"
codesign --verify --deep --strict "$app"
