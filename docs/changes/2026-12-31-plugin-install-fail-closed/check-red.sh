#!/usr/bin/env bash
# WHAT: runs this change's eleven tests against the source before the fix and checks that
#       the six named tests fail there while the five controls pass.
# WHY: exit 65 alone also means "did not compile", so this checks which tests failed; and
#      it takes the test file from a commit, so the tests it proves red are the ones that ship.
set -euo pipefail
base=0fa9f23921577b0ec96c00460f28a3bb042547de
class=PluginInstallTests
ref=${1:-HEAD}
repo=$(git rev-parse --show-toplevel)
tests=NoteClarityTests/$class.swift
red=(
    testAPluginDeletedAfterTheFolderCouldNotBeSearchedStaysDeleted
    testALinkedCopyThatCannotBeCheckedStaysDeletedLater
    testAPluginFolderThatCannotBeSearchedKeepsItsID
    testALinkedPluginWhoseFolderIsAwayKeepsItsID
    testANumberTooLargeToReadDoesNotHideTheID
    testReinstallingDoesNotMoveTheApprovalOfAnEditedCopy
)
# Controls: a run where everything fails proves nothing.
controls=(
    testAFolderThatCannotBeLockedNamesOnlyThePluginsInIt
    testIDsAreRememberedWhileThePluginsFolderCannotBeSearched
    testAFolderWithoutAManifestGivesUpItsID
    testReinstallingTheApprovedCodeKeepsItOnAndApproved
    testTheReadmeStepsBringTheOriginalBackAtTheSecondTryAfterAFailure
)
only=()
for test in "${red[@]}" "${controls[@]}"; do only+=("-only-testing:NoteClarityTests/$class/$test"); done
git -C "$repo" cat-file -e "$base^{commit}" || { echo "base commit $base not found" >&2; exit 1; }
scratch=$(mktemp -d)
trap 'git -C "$repo" worktree remove --force "$scratch/red" 2>/dev/null; rm -rf "$scratch"' EXIT
git -C "$repo" worktree add --detach "$scratch/red" "$base" >/dev/null 2>&1
git -C "$repo" show "$ref:$tests" > "$scratch/red/$tests"
set +e
(cd "$scratch/red" && bash Scripts/test.sh -derivedDataPath "$scratch/build" "${only[@]}") > "$scratch/log" 2>&1
status=$?
set -e
[[ $status -eq 65 ]] || { echo "expected exit 65, got $status" >&2; exit 1; }
# Setup fails by throwing, which XCTest counts as unexpected: none is allowed.
grep -Eq 'Executed 11 tests, with [0-9]+ failures \(0 unexpected\)' "$scratch/log" \
    || { echo 'not all 11 tests ran, or one failed in setup' >&2; exit 1; }
# Behaviour assertions tag their message; any other failure is refused.
if grep -E "$class\.swift:[0-9]+: error: " "$scratch/log" | grep -v 'XCTAssertEqual failed.*BEHAVIOUR: '; then
    echo 'a failure that is not a tagged behaviour assertion' >&2; exit 1
fi
for test in "${red[@]}"; do
    grep -Eq "error: -\[NoteClarityTests\.$class $test\] : XCTAssertEqual failed.*BEHAVIOUR: " "$scratch/log" \
        || { echo "no behaviour assertion failed in: $test" >&2; exit 1; }
done
for test in "${controls[@]}"; do
    grep -q "$test\]' passed" "$scratch/log" || { echo "control did not pass: $test" >&2; exit 1; }
done
grep -E 'Executed [0-9]+ tests' "$scratch/log" | tail -1
