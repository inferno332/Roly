#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds and tests quietly: prints only problems and the result.
cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
log=.build/check.log
# Swift leaves empty folders in the temporary folder, so this gets one of its own that goes when it ends.
TMPDIR=$(mktemp -d) && export TMPDIR && trap 'rm -rf "$TMPDIR"' EXIT
swift build >"$log" 2>&1 && swift test >>"$log" 2>&1
status=$?
# Loading the app's frameworks in a test makes macOS log a CoreData line. Roly does not use CoreData.
grep -E 'error:|warning:|fatal|✘' "$log" | grep -v '^CoreData: ' | sort -u | cut -c1-300 | head -30
grep -E 'Executed [0-9]+ tests|Test run with' "$log" | sed 's/^[[:space:]]*//' | sort -u | tail -2
[ $status -eq 0 ] && echo "OK" || echo "FAILED, see $log"
exit $status
