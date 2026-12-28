#!/bin/sh
# ./build.sh        builds build/Notch.app
# ./build.sh test   builds build/NotchTest.app, which clicks through itself and has its own settings
# ./build.sh all    builds Notch.app for both Apple silicon and Intel Macs
# Needs only Apple's command line tools and bun (for engine.js).
set -e
cd "$(dirname "$0")"
NAME=Notch FLAGS=-O FILES="Sources/*.swift" ARCHS=arm64
[ "$1" = test ] && NAME=NotchTest FLAGS="-O -DTESTS" FILES="Sources/*.swift Tests/*.swift"
[ "$1" = all ] && ARCHS="arm64 x86_64"
A=build/$NAME.app/Contents
rm -rf build/$NAME.app && mkdir -p $A/MacOS $A/Resources
bun build engine/entry.js --format=iife --outfile=$A/Resources/engine.js > /dev/null
cp Info.plist $A/
plutil -replace CFBundleExecutable -string $NAME $A/Info.plist
[ $NAME = NotchTest ] && plutil -replace CFBundleIdentifier -string local.personal.notch.test $A/Info.plist
for arch in $ARCHS; do swiftc -swift-version 5 $FLAGS -target $arch-apple-macosx14.0 $FILES -o build/$NAME-$arch & done; wait
lipo -create $(for arch in $ARCHS; do echo build/$NAME-$arch; done) -output $A/MacOS/$NAME
rm build/$NAME-*
codesign --force --sign - build/$NAME.app
