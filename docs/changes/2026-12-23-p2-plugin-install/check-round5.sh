#!/usr/bin/env bash
# WHAT: proves the three tests for Codex round 5 findings 7 to 9 ran and passed.
# WHY: a suite that passes without them proves nothing about those findings.
set -euo pipefail
repo=$(git rev-parse --show-toplevel)
log=$(mktemp)
trap 'rm -f "$log"' EXIT
(cd "$repo" && bash Scripts/test.sh -only-testing:NoteClarityTests/PluginInstallTests) > "$log" 2>&1
for test in \
    testAnIDStaysReservedWhenItsManifestDoesNotDecode \
    testARecordFailureEnablesAndGrantsNothing \
    testARecordFailureOverwritesNoExistingCopy; do
    grep -q "$test\]' passed" "$log" || { echo "did not pass: $test" >&2; exit 1; }
done
grep -E 'Executed [0-9]+ tests' "$log" | tail -1
