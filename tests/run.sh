#!/bin/bash
set -eu
mkdir -p build
swiftc mac-sender/{Wire,Video,Audio,Quality}.swift tests/Loop.swift -o build/loop
build/loop
javac -d build android-receiver/src/main/java/fr/medcast/{Pair,Wire}.java tests/Test.java
java -ea -cp build fr.medcast.Test
