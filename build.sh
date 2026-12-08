#!/bin/sh
# Build floatview with the Command Line Tools only (no Xcode project).
set -e
cd "$(dirname "$0")"
swiftc -O floatview.swift -o floatview
echo "built ./floatview"
