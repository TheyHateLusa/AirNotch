#!/bin/sh
# ./build.sh        builds AirNotch.app and prints where it is
# ./build.sh test   builds AirNotchTest.app, which clicks through itself and has its own settings
# ./build.sh all    builds AirNotch.app for both Apple silicon and Intel Macs
# Needs only Apple's command line tools and bun (for engine.js).
set -e
cd "$(dirname "$0")"
NAME=AirNotch FLAGS=-O FILES="Sources/*.swift" ARCHS=arm64
[ "$1" = test ] && NAME=AirNotchTest FLAGS="-O -DTESTS" FILES="Sources/*.swift Tests/*.swift"
[ "$1" = all ] && ARCHS="arm64 x86_64"
# Not in this folder: iCloud tags apps kept in Documents, and macOS then refuses to sign them.
OUT="$HOME/Library/Caches/notch-build"
A=$OUT/$NAME.app/Contents
rm -rf "$OUT/$NAME.app" && mkdir -p $A/MacOS $A/Resources
bun build engine/entry.js --format=iife --outfile=$A/Resources/engine.js > /dev/null
cp Info.plist $A/
cp LICENSE engine/js-yaml.LICENSE icon/AirNotch.icns $A/Resources/
plutil -replace CFBundleExecutable -string $NAME $A/Info.plist
[ $NAME = AirNotchTest ] && plutil -replace CFBundleIdentifier -string io.github.theyhatelusa.airnotch.test $A/Info.plist
for arch in $ARCHS; do swiftc -swift-version 5 $FLAGS -target $arch-apple-macosx14.0 $FILES -o $OUT/$NAME-$arch & done; wait
lipo -create $(for arch in $ARCHS; do echo $OUT/$NAME-$arch; done) -output $A/MacOS/$NAME
rm $OUT/$NAME-*
codesign --force --sign - $OUT/$NAME.app
codesign --verify --strict $OUT/$NAME.app
echo "$OUT/$NAME.app"
