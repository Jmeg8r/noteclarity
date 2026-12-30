#!/usr/bin/env bash
# WHAT: runs this branch's TextFidelityTests against the source before the fix and checks
#       that the named tests fail there while the controls pass.
# WHY: exit 65 alone also means "did not compile", so this checks which tests failed; and
#      it takes the test file from HEAD, so the tests it proves red are the ones that ship.
set -euo pipefail
base=8432bf39a07f8a11f8faea28225edfd92fd6089e
repo=$(git rev-parse --show-toplevel)
tests=NoteClarityTests/TextFidelityTests.swift
git -C "$repo" cat-file -e "$base^{commit}" || { echo "base commit $base not found" >&2; exit 1; }
scratch=$(mktemp -d)
trap 'git -C "$repo" worktree remove --force "$scratch/red" 2>/dev/null; rm -rf "$scratch"' EXIT
git -C "$repo" worktree add --detach "$scratch/red" "$base" >/dev/null 2>&1
git -C "$repo" show "HEAD:$tests" > "$scratch/red/$tests"
set +e
(cd "$scratch/red" && bash Scripts/test.sh -derivedDataPath "$scratch/build" \
    -only-testing:NoteClarityTests/TextFidelityTests) > "$scratch/log" 2>&1
status=$?
set -e
[[ $status -eq 65 ]] || { echo "expected exit 65, got $status" >&2; exit 1; }
grep -q 'Executed 13 tests' "$scratch/log" || { echo 'the 13 tests did not all run (a build failure?)' >&2; exit 1; }
red=(
    testPluginWritesLeaveNoCarriageReturnInTheBuffer
    testReplaceSelectionPutsTheCaretAfterTheNormalizedText
    testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding
    testBOMlessUTF16DecodesAndEncodesToTheSameBytes
    testBOMlessUTF16FilesSaveWithoutGainingAMark
    testBOMlessUTF16EncodingSurvivesReloadSessionAndSaveAs
    testTheChosenFormAndWhatCanBeReadBackDecideTheMark
    testUTF16EntriesHaveTheNamesInTheSpec
    testSessionFileStaysReadableByOlderBuilds
)
for test in "${red[@]}"; do
    grep -q "$test\]' failed" "$scratch/log" || { echo "did not fail: $test" >&2; exit 1; }
done
# Controls: a run where everything fails proves nothing.
for test in \
    testUTF16FilesWithAMarkKeepItOnSave \
    testStoredEncodingValuesKeepTheirMeaning \
    testASessionRestoresEveryStoredEncoding \
    testABOMlessFileThatCouldNotBeRecognisedIsSavedWithAMark; do
    grep -q "$test\]' passed" "$scratch/log" || { echo "control did not pass: $test" >&2; exit 1; }
done
# Each red test must fail at an assertion about behaviour, not in setup.
# - Setup fails by throwing (`need`, the open and save helpers, XCTUnwrap), which XCTest
#   counts as an unexpected failure: none is allowed.
# - Every behaviour assertion goes through `expect`, which tags its message. Any failure
#   in this file without the tag is refused, and every red test needs a tagged one.
grep -Eq 'Executed 13 tests, with [0-9]+ failures \(0 unexpected\)' "$scratch/log" \
    || { echo 'a test threw: a failure in setup, before the behaviour it names' >&2; exit 1; }
if grep -E 'TextFidelityTests\.swift:[0-9]+: error: ' "$scratch/log" | grep -v 'XCTAssertEqual failed.*BEHAVIOUR: '; then
    echo 'a failure that is not a tagged behaviour assertion' >&2; exit 1
fi
for test in "${red[@]}"; do
    grep -Eq "error: -\[NoteClarityTests\.TextFidelityTests $test\] : XCTAssertEqual failed.*BEHAVIOUR: " "$scratch/log" \
        || { echo "no behaviour assertion failed in: $test" >&2; exit 1; }
done
grep -E 'Executed [0-9]+ tests' "$scratch/log" | tail -1
