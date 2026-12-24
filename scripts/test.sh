#!/bin/sh
# Runs unit tests. Command Line Tools ship Swift Testing but SwiftPM does not find it,
# so pass the framework paths. With full Xcode installed, plain `swift test` works.
cd "$(dirname "$0")/.."
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if xcode-select -p | grep -q CommandLineTools; then
  exec swift test -Xswiftc -F$FW -Xlinker -F$FW -Xlinker -rpath -Xlinker $FW -Xlinker -rpath -Xlinker $LIB "$@"
else
  exec swift test "$@"
fi
