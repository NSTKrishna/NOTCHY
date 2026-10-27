#!/bin/zsh
# `swift test` for machines with only the Command Line Tools, whose Testing.framework is
# outside the default search paths. With full Xcode, plain `swift test` works.
set -e
cd "${0:A:h}/.."

FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
if [[ -d $FRAMEWORKS ]] && ! xcode-select -p | grep -q Xcode.app; then
  swift test -Xswiftc -F -Xswiftc $FRAMEWORKS -Xlinker -F -Xlinker $FRAMEWORKS \
    -Xlinker -rpath -Xlinker $FRAMEWORKS "$@"
else
  swift test "$@"
fi
