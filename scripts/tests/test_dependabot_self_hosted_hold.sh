#!/bin/bash
# Regression test: a pull request from a fork never starts a job on the
# self-hosted runner.
#
# This public fork runs CI on a personal Mac. A fork PR that reached that
# runner would execute untrusted code there. The guard is the same-repo
# clause on every `[self-hosted, local]` job a PR event can start:
#   github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository
#
# Jobs are discovered rather than assumed, then compared with a written list
# in both directions: a new self-hosted PR job is unreviewed until it is
# listed, and a listed job that vanished from discovery is a failure rather
# than a silent pass. The condition itself is compared byte for byte, because
# token matching would accept a near-miss that inverts the guard.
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

TMP="$(mktemp -d)"

# Jobs on a self-hosted runner in a workflow a PR event can start, as
# `<workflow file>:<job>`.
self_hosted_pr_jobs() {
    local file="$1"
    awk '
        /^on:/ { inon = 1 }
        /^on:.*(pull_request|workflow_run)/ { pr = 1 }
        inon && /^  (pull_request|pull_request_target|workflow_run):/ { pr = 1 }
        /^[^[:space:]#]/ && !/^on:/ { inon = 0 }
        END { exit pr ? 0 : 1 }
    ' "$file" || return 0
    awk "$CI_YAML_JOB_TRACK"'
        $0 ~ /^[[:space:]]*#/ { next }
        job != "" && /^    runs-on:/ { inruns = 1; if ($0 ~ /self-hosted/) print job; next }
        inruns && /^      - / { if ($0 ~ /self-hosted/) print job; next }
        { inruns = 0 }
    ' "$file" | sort -u | sed "s|^|${file##*/}:|"
}

# Control: the discovery sees a self-hosted PR job, in either runs-on
# spelling, and ignores the same job when no PR event can start it.
cat > "$TMP/probe.yml" <<'YAML'
on:
  pull_request:
jobs:
  inline:
    runs-on: [self-hosted, local]
  listed:
    runs-on:
      - self-hosted
  hosted:
    runs-on: ubuntu-latest
YAML
probe_pr="$(self_hosted_pr_jobs "$TMP/probe.yml" | tr '\n' ' ')"
sed 's/^  pull_request:$/  push:/' "$TMP/probe.yml" > "$TMP/probe-push.yml"
probe_push="$(self_hosted_pr_jobs "$TMP/probe-push.yml")"
if [ "$probe_pr" = "probe.yml:inline probe.yml:listed " ] && [ -z "$probe_push" ]; then
    ok "discovery_control"
else
    bad "discovery_control" "pr='$probe_pr' push='$probe_push'"
fi
rm -f "$TMP/probe.yml" "$TMP/probe-push.yml"

SELF_HOSTED_PR_JOBS="ci.yml:analyze
ci.yml:audiotap-coverage
ci.yml:lint
ci.yml:test"

found=""
for wf in "$ROOT"/.github/workflows/*.yml; do
    found="$found$(self_hosted_pr_jobs "$wf")
"
done
found="$(printf '%s' "$found" | sed '/^$/d' | sort)"
if [ "$found" = "$SELF_HOSTED_PR_JOBS" ]; then
    ok "self-hosted PR jobs are the reviewed list"
else
    bad "self-hosted PR jobs" "a PR event can reach a self-hosted job this test does not guard, or a guarded one moved. Give a new job the same-repo guard and list it here.
    listed:
$SELF_HOSTED_PR_JOBS
    found:
$found"
fi

# Combined with the fail-closed `changes` condition. Compared whole so a
# rewrite that drops the same-repo clause, or that uses `!=` on the repo
# name, cannot pass.
EXPECTED="\${{ !cancelled() && (needs.changes.result != 'success' || needs.changes.outputs.code == 'true') && (github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository) }}"
for entry in $SELF_HOSTED_PR_JOBS; do
    wf="${entry%%:*}"; job="${entry#*:}"
    cond="$(ci_job_condition "$ROOT/.github/workflows/$wf" "$job")"
    if [ "$cond" = "$EXPECTED" ]; then
        ok "$wf:$job stays off the self-hosted runner for a fork PR"
    else
        bad "$wf:$job" "its condition is not the guarded one, so a fork PR can start it on the self-hosted runner.
    expected: $EXPECTED
    actual:   $cond"
    fi
done

# release.yml is off pull requests, so discovery above does not see `build`.
# The job still runs on the self-hosted runner and must keep the same guard.
build_cond="$(ci_job_condition "$ROOT/.github/workflows/release.yml" build)"
if [ "$build_cond" = "$EXPECTED" ]; then
    ok "release.yml:build stays off the self-hosted runner for a fork PR"
else
    bad "release.yml:build" "its condition is not the guarded one.
    expected: $EXPECTED
    actual:   $build_cond"
fi

rmdir "$TMP"

echo
if [ "$FAILED" -eq 0 ]; then
    echo "$PASSED checks passed"
else
    echo "Some checks FAILED."
fi
exit "$FAILED"
