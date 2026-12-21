#!/bin/bash
# Regression test: a required check may not pass by being skipped.
#
# The reasoning lives next to the `changes` job in ci.yml and release.yml, where
# a reader of those files finds it. In short: a job whose `changes` dependency
# did not succeed is skipped, and a skipped required check counts as a pass.
#
# What is specific to this test, and the reason it looks the way it does:
#
# The condition is compared BYTE FOR BYTE against the one expected form rather
# than searched for tokens. Token matching cannot do this job: the shape
# `!cancelled() && needs.changes.result == 'success' && ...` contains every
# token the real condition is made of and is exactly the hole this test exists
# to prevent. All guarded jobs carry the identical line, so the strict
# comparison costs nothing and is the only form that refuses the near-miss.
#
# The jobs are named in a written list rather than discovered. A parser that
# checks whatever it recognises reports success after a job leaves its view:
# spelling the dependency `needs: [changes]`, or putting a comment after it,
# made an earlier version inspect four jobs where five depend on `changes`.
# The list and the workflow then hold each other accountable in both
# directions, which is what the job-list check below is for.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../lib/ci-yaml.sh
source "$ROOT/scripts/lib/ci-yaml.sh"
PASSED=0
FAILED=0

ok()  { echo "$1 ... PASS"; PASSED=$(( PASSED + 1 )); }
bad() { echo "$1 ... FAIL: $2"; FAILED=1; }

# The one accepted condition, with the leading `$` escaped so the shell
# leaves it alone: the value below is the literal text a job must carry.
# The same-repo clause is part of the pin: these jobs run on the self-hosted
# runner, and a fork PR must not reach it.
EXPECTED="\${{ !cancelled() && (needs.changes.result != 'success' || needs.changes.outputs.code == 'true') && (github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository) }}"

# The jobs that must carry it, named per workflow. An explicit list is what
# makes a job DISAPPEARING from the scan a failure: a parser that simply walks
# whatever it recognises reports "all found jobs pass" after a job is renamed,
# rewritten to the `needs: [changes]` list form, or given a trailing comment.
CI_GUARDED="lint analyze test audiotap-coverage"
RELEASE_GUARDED="build"

check_workflow() {
    local wf="$1" expected_jobs="$2"
    local file="$ROOT/.github/workflows/$wf"
    [ -f "$file" ] || { bad "$wf" "workflow not found"; return; }

    local job cond actual
    for job in $expected_jobs; do
        cond="$(ci_job_condition "$file" "$job")"
        if [ -z "$cond" ]; then
            bad "$wf:$job" "this job is required to carry the fail-closed condition but has no \`if:\` at all, or no longer exists under this name. If it was renamed, rename it here too; do not drop it."
            continue
        fi
        if [ "$cond" != "$EXPECTED" ]; then
            bad "$wf:$job" "its condition is not the fail-closed one, so a \`changes\` that times out or errors would skip this required check and branch protection would count the skip as a pass.
    expected: $EXPECTED
    actual:   $cond"
            continue
        fi
        ok "$wf:$job"
    done

    # The `changes` job's comment quotes the condition verbatim, as the one
    # place a reader is sent to. A quoted example that drifts from the thing it
    # documents is worse than none, and nothing else would notice: the drift
    # would be in a comment, where no workflow run and no diff review looks.
    # Match the comment block of the `changes` job specifically. Searching the
    # whole file for a comment line is satisfied by any comment anywhere, a
    # historical note at the end of the file included, while the block a reader
    # is actually sent to says something else.
    if ci_job_comment "$file" changes | grep -qF "$EXPECTED"; then
        ok "$wf:documented-condition"
    else
        bad "$wf" "the \`changes\` job's comment no longer quotes the condition the guarded jobs carry, so the explanation a reader is sent to shows something the workflow does not do."
    fi

    # The reverse direction: a NEW job that depends on `changes` and is not in
    # the list above is unreviewed, and a job that vanished from the file while
    # staying in the list is caught by the loop. Together these two make the
    # list and the workflow hold each other accountable.
    actual="$(ci_jobs_depending_on "$file" changes | tr '\n' ' ')"
    local expected_sorted
    expected_sorted="$(printf '%s\n' $expected_jobs | sort -u | tr '\n' ' ')"
    if [ "$actual" != "$expected_sorted" ]; then
        bad "$wf" "the jobs depending on \`changes\` are not the ones this test guards. If a job was added, give it the fail-closed condition and list it here; if one was removed, remove it here.
    guarded:  $expected_sorted
    in file:  $actual"
    else
        ok "$wf:job-list"
    fi
}

check_workflow ci.yml "$CI_GUARDED"
check_workflow release.yml "$RELEASE_GUARDED"

echo
if [ "$FAILED" -eq 0 ]; then
    echo "$PASSED checks passed"
else
    echo "Some checks FAILED."
fi
exit "$FAILED"
