#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# For CI: starts dist/Roly.app and fails when it ends by itself within 15 seconds.
cd "$(dirname "$0")/.." || exit 1
output="$(mktemp)"
dist/Roly.app/Contents/MacOS/Roly > "$output" 2>&1 & pid=$!
sleep 15
cat "$output"
if kill "$pid" 2>/dev/null; then echo "Roly started and kept running"; exit 0; fi
report="$(scripts/explain-failure.sh crashes)"
echo "$report"
# GitHub's Intel Macs are virtual and have no graphics chip that Metal knows. macOS then ends every app that draws.
# The app's own output says so at once. The crash report can come too late.
if [[ "$(uname -m)" == x86_64 && "$(sysctl -n kern.hv_vmm_present)" == 1 ]] \
  && { cat "$output"; sed -n '/^Roly-/,/^[^ ]/p' <<<"$report"; } | grep -q 'MTLLoader sliceIDForDevice'; then
  echo "::warning::Start not checked: macOS cannot draw on this virtual Mac"
  exit 0
fi
exit 1
