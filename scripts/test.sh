#!/bin/zsh
# `swift test` for machines with only the Command Line Tools: their Testing.framework and the
# @Test macro plugin sit outside the default search paths. With full Xcode, plain `swift test` works.
set -e
cd "${0:A:h}/.."

CLT=/Library/Developer/CommandLineTools
FRAMEWORKS=$CLT/Library/Developer/Frameworks
PLUGINS=$CLT/usr/lib/swift/host/plugins/testing
if [[ -d $FRAMEWORKS ]] && ! xcode-select -p | grep -q Xcode.app; then
  swift test \
    -Xswiftc -F -Xswiftc $FRAMEWORKS \
    -Xswiftc -plugin-path -Xswiftc $PLUGINS \
    -Xlinker -F -Xlinker $FRAMEWORKS -Xlinker -rpath -Xlinker $FRAMEWORKS "$@"
else
  swift test "$@"
fi
