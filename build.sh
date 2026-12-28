#!/bin/sh
# Builds build/Notch.app. Needs only Apple's command line tools and bun (for engine.js).
set -e
cd "$(dirname "$0")"
A=build/Notch.app/Contents
rm -rf build/Notch.app && mkdir -p $A/MacOS $A/Resources
bun build engine/entry.js --format=iife --outfile=$A/Resources/engine.js > /dev/null
cp Info.plist $A/
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/*.swift -o $A/MacOS/Notch
codesign --force --sign - build/Notch.app
