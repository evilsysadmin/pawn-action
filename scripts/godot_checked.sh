#!/usr/bin/env bash
# Godot can report script errors but exit zero. Fail on those diagnostics
# without losing the original process exit status or swallowing output.
set -euo pipefail

if [[ "${1:-}" == --self-test ]]; then
    self="${BASH_SOURCE[0]}"
    bash "$self" bash -c 'echo "ordinary Godot output"'
    if bash "$self" bash -c 'echo "SCRIPT ERROR: Compile Error: fixture" >&2'; then
        echo "ERROR: checker accepted a Godot script error" >&2
        exit 1
    fi
    if bash "$self" bash -c 'echo "ERROR: Failed to load script fixture" >&2'; then
        echo "ERROR: checker accepted a failed script load" >&2
        exit 1
    fi
    if bash "$self" bash -c 'echo "Parse Error: fixture"'; then
        echo "ERROR: checker accepted a parse error" >&2
        exit 1
    fi
    rc=0
    bash "$self" bash -c 'exit 17' || rc=$?
    [[ "$rc" == 17 ]]
    exit 0
fi
(( $# > 0 )) || exit 64
log="$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/godot-checked.XXXXXX")"
trap 'rm -f -- "$log"' EXIT
# An if condition disables errexit for the pipeline; capture PIPESTATUS
# immediately and preserve the child status independently of tee.
if "$@" 2>&1 | tee "$log"; then
    :
else
    statuses=("${PIPESTATUS[@]}")
    if (( statuses[0] != 0 )); then
        exit "${statuses[0]}"
    fi
    exit "${statuses[1]}"
fi
if grep -Eq 'SCRIPT ERROR:|ERROR: Failed to load script|Parse Error:' "$log"; then
    echo "Godot script diagnostics detected despite successful exit" >&2
    exit 1
fi
