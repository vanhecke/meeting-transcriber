#!/bin/bash
# Regression test: the stable-tag ruleset may only require check contexts
# that a remaining workflow actually produces.
#
# A required context that never reports blocks every stable `v*` tag. That
# is what happens when a workflow is deleted and `.github/tag-ruleset.json`
# still names its jobs. The contexts are compared as whole strings against
# the names GitHub reports: a job id, or the job's `name:` with matrix
# values substituted.
#
# No EXIT trap: without one an abort of this file exits non-zero, so it needs
# no completion sentinel.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../lib/ci-yaml.sh
source "$ROOT/scripts/lib/ci-yaml.sh"
PASSED=0
FAILED=0

ok()  { echo "$1 ... PASS"; PASSED=$(( PASSED + 1 )); }
bad() { echo "$1 ... FAIL: $2"; FAILED=1; }

RULESET="$ROOT/.github/tag-ruleset.json"
[ -f "$RULESET" ] || { echo "tag-ruleset.json ... FAIL: file not found"; exit 1; }

# GitHub check-run names for every job in the remaining workflows.
workflow_contexts() {
    local file="$1" job name key
    # Job keys only: two-space indent, nothing after the colon. The shared
    # tracker consumes those lines, so this scan matches them directly.
    for job in $(awk '/^  [A-Za-z0-9_-]+:[[:space:]]*$/ { name = $1; sub(/:$/, "", name); print name }' "$file"); do
        name="$(ci_job_body "$file" "$job" | awk '/^    name:/ { sub(/^    name:[[:space:]]*/, ""); print; exit }')"
        [ -n "$name" ] || name="$job"
        case "$name" in
            *'${{ matrix.'*'}'* )
                key="$(printf '%s' "$name" | sed -n 's/.*\${{ matrix\.\([A-Za-z0-9_]*\) }}.*/\1/p')"
                if [ -z "$key" ]; then
                    echo "$name"
                    continue
                fi
                ci_matrix_values "$file" "$job" "$key" | while IFS= read -r value; do
                    [ -n "$value" ] || continue
                    printf '%s\n' "$name" | sed "s/\${{ matrix\.${key} \}}/${value}/"
                done
                ;;
            *)
                printf '%s\n' "$name"
                ;;
        esac
    done
}

produced=""
for wf in "$ROOT"/.github/workflows/*.yml; do
    produced="$produced$(workflow_contexts "$wf")
"
done
produced="$(printf '%s' "$produced" | sed '/^$/d' | sort -u)"

if [ -z "$produced" ]; then
    bad "remaining workflows produce check contexts" "no job names were found under .github/workflows, so this test inspected nothing"
fi

required="$(jq -r '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context' "$RULESET")"
if [ -z "$required" ]; then
    bad "tag-ruleset.json lists required contexts" "no required_status_checks contexts were found"
fi

missing=""
while IFS= read -r context; do
    [ -n "$context" ] || continue
    if printf '%s\n' "$produced" | grep -qxF "$context"; then
        ok "ruleset context \`$context\` is produced by a remaining workflow"
    else
        missing="$missing$context
"
        bad "ruleset context \`$context\`" "no remaining workflow produces this check name, so a stable tag can never satisfy the ruleset"
    fi
done <<< "$required"

# Pin the trimmed set so a later edit cannot drop a remaining CI check or
# put a deleted lane back without this test noticing.
expected="analyze
lint
test (appstore)
test (homebrew)"
actual="$(printf '%s\n' "$required" | sed '/^$/d' | sort)"
if [ "$actual" = "$expected" ]; then
    ok "tag-ruleset.json requires only the remaining CI checks"
else
    bad "tag-ruleset.json required contexts" "the ruleset is not the trimmed CI set.
    expected:
$expected
    actual:
$actual"
fi

echo
if [ "$FAILED" -eq 0 ]; then
    echo "$PASSED checks passed"
else
    echo "Some checks FAILED."
fi
exit "$FAILED"
