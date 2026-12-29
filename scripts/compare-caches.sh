#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Compares Roly's searches for caches and build folders with Mole's on this Mac. Only reads.
# Usage: scripts/compare-caches.sh [builds]
cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
swift build --product CacheCompare >.build/compare.log 2>&1 || { grep -E 'error:' .build/compare.log | head -20; exit 1; }
exec "$(swift build --show-bin-path)/CacheCompare" "$@"
