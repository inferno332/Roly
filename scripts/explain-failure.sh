#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# For CI: after scripts/check.sh has failed, prints what went wrong instead of the whole log.
# With `crashes` as argument, only the crash reports.
cd "$(dirname "$0")/.." || exit 1
if [[ "${1:-}" != crashes ]]; then
log=.build/check.log
echo "== Log without the tests that passed"
grep -vE 'passed after|started\.$|^\[[0-9]+/[0-9]+\]' "$log" | tail -150
echo "== Tests that started and did not end"
names() { sed -nE "s/^. Test (.+)\(.*\) $1.*/\1/p" "$log" | sort -u; }
comm -23 <(names 'started') <(names '(with [0-9]+ test cases )?(passed|failed|skipped)')
fi
echo "== Crash reports"
# macOS writes them a moment after the crash.
sleep 10
python3 - <<'P'
import glob, json, os
for path in sorted(glob.glob(os.path.expanduser('~/Library/Logs/DiagnosticReports/*.ips')))[-3:]:
    head, body = open(path).read().split('\n', 1)
    report = json.loads(body)
    print(os.path.basename(path), report.get('termination'), report.get('asi'))
    images = report.get('usedImages', [])
    frames = report['threads'][report.get('faultingThread', 0)]['frames'] + report.get('lastExceptionBacktrace', [])
    for frame in frames[:60]:
        image = images[frame['imageIndex']].get('name', '?') if images else '?'
        print('  ', image, frame.get('symbol', hex(frame.get('imageOffset', 0))), frame.get('sourceFile', ''), frame.get('sourceLine', ''))
P
