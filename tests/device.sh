#!/bin/bash
set -eu
mkdir -p build
swiftc mac-sender/{Wire,Network,Audio,Video,Capture}.swift tests/{TVTest,Window}.swift -o build/tvtest
build/tvtest "$@"
