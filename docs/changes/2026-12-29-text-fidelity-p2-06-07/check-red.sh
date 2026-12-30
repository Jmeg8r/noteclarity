#!/usr/bin/env bash
# WHAT: proves the new tests fail on the behaviour before the fix, and the controls pass.
# WHY: exit 65 alone also means "did not compile", so this checks which tests failed.
set -euo pipefail
repo=$(git rev-parse --show-toplevel)
red=$(git -C "$repo" log --format=%H -1 --grep='^test(text-fidelity): red')
[[ -n "$red" ]] || { echo 'no red commit found' >&2; exit 1; }
scratch=$(mktemp -d)
trap 'git -C "$repo" worktree remove --force "$scratch/red"; rm -rf "$scratch"' EXIT
git -C "$repo" worktree add --detach "$scratch/red" "$red" >/dev/null 2>&1
set +e
(cd "$scratch/red" && bash Scripts/test.sh -derivedDataPath "$scratch/build" \
    -only-testing:NoteClarityTests/TextFidelityTests) > "$scratch/log" 2>&1
status=$?
set -e
[[ $status -eq 65 ]] || { echo "expected exit 65, got $status" >&2; exit 1; }
for test in \
    testPluginWritesLeaveNoCarriageReturnInTheBuffer \
    testReplaceSelectionPutsTheCaretAfterTheNormalizedText \
    testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding \
    testBOMlessUTF16FilesSaveUneditedWithIdenticalBytes \
    testUTF16EntriesHaveTheNamesInTheSpec \
    testBOMlessUTF16EncodingSurvivesSessionReloadAndSaveAs \
    testChoosingAUTF16FormDecidesWhetherTheSaveWritesAMark \
    testBOMlessUTF16DecodesAndEncodesToTheSameBytes; do
    grep -q "$test\]' failed" "$scratch/log" || { echo "did not fail: $test" >&2; exit 1; }
done
# Controls: a run where everything fails proves nothing.
for test in \
    testUTF16FilesWithAMarkSaveUneditedWithIdenticalBytes \
    testStoredEncodingValuesKeepTheirMeaning \
    testASessionInTheCurrentFormatRestoresEveryEncoding; do
    grep -q "$test\]' passed" "$scratch/log" || { echo "control did not pass: $test" >&2; exit 1; }
done
grep -E 'Executed [0-9]+ tests' "$scratch/log" | tail -1
