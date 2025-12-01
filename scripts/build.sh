#!/bin/sh

set -e

scripts/build-single-file.sh .darklua-bundle.json build/zlib.luau
DEV=true scripts/build-single-file.sh .darklua-bundle.json build/debug/zlib.luau
scripts/build-roblox-model.sh .darklua.json build/zlib.rbxm
DEV=true scripts/build-roblox-model.sh .darklua.json build/debug/zlib.rbxm
