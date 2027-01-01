#!/usr/bin/env bash
# WHAT: runs this change's six tests against the seam commit, which is the source before the fix
#       with the encoding question made replaceable, and checks that three fail there while the
#       three controls pass.
# WHY: exit 65 alone also means "did not compile", so this checks which tests failed; it takes the
#      test file from a commit, so the tests it proves red are the ones that ship; and it checks
#      that the seam commit changes one source file, and that nothing but this change's three
#      documents lies between it and main as released.
set -euo pipefail
released=0c8fc7ba93ff707c142ffb2154ffa481bd57df48
base=814f270772ad74be8031275d9c6f1b0bfa22d064
class=EditDuringEncodingQuestionTests
ref=${1:-HEAD}
repo=$(git rev-parse --show-toplevel)
tests=NoteClarityTests/$class.swift
red=(
    testConvertStopsWhenTheTextChangedDuringTheQuestion
    testSaveLossyStopsWhenTheTextChangedDuringTheQuestion
    testClosingKeepsATabWhoseTextChangedDuringTheQuestion
)
# Controls: a run where everything fails proves nothing.
controls=(
    testConvertWithoutAChangeSavesAsUTF8
    testSaveLossyWithoutAChangeSaves
    testCancelWritesNothing
)
only=()
for test in "${red[@]}" "${controls[@]}"; do only+=("-only-testing:NoteClarityTests/$class/$test"); done
for commit in "$released" "$base"; do
    git -C "$repo" cat-file -e "$commit^{commit}" || { echo "commit $commit not found" >&2; exit 1; }
done
folder=docs/changes/2027-01-01-apps-116-edit-during-encoding-question
seam=$(git -C "$repo" diff --name-only "$base^" "$base")
[[ $seam == NoteClarity/App/AppState.swift ]] \
    || { echo "the seam commit changes more than AppState.swift: $seam" >&2; exit 1; }
before=$(git -C "$repo" diff --name-only "$released" "$base^" | sort | tr '\n' ' ')
[[ $before == "$folder/evals.md $folder/intent.md $folder/plan.md " ]] \
    || { echo "more than this change's three documents lies before the seam commit: $before" >&2; exit 1; }
scratch=$(mktemp -d)
trap 'git -C "$repo" worktree remove --force "$scratch/red" 2>/dev/null; rm -rf "$scratch"' EXIT
git -C "$repo" worktree add --detach "$scratch/red" "$base" >/dev/null 2>&1
git -C "$repo" show "$ref:$tests" > "$scratch/red/$tests"
set +e
(cd "$scratch/red" && bash Scripts/test.sh -derivedDataPath "$scratch/build" "${only[@]}") > "$scratch/log" 2>&1
status=$?
set -e
[[ $status -eq 65 ]] || { echo "expected exit 65, got $status" >&2; tail -30 "$scratch/log" >&2; exit 1; }
# Setup fails by throwing, which XCTest counts as unexpected: none is allowed.
grep -Eq 'Executed 6 tests, with [0-9]+ failures \(0 unexpected\)' "$scratch/log" \
    || { echo 'not all 6 tests ran, or one failed in setup' >&2; exit 1; }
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
