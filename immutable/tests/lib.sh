# Minimal test helpers, sourced by each immutable/tests/test-*.sh.
# Every check prints one PASS or FAIL line; t_done exits 1 if any failed.

# shellcheck disable=SC2034 # used by the test files
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
T_FAILED=0
T_TMP=$(mktemp -d)
trap 'rm -rf "$T_TMP"' EXIT

t_pass() { echo "PASS  $T_NAME: $1"; }
t_fail() { echo "FAIL  $T_NAME: $1"; T_FAILED=1; }

# t_eq <description> <expected> <actual>
t_eq() {
	if [ "$2" = "$3" ]; then
		t_pass "$1"
	else
		t_fail "$1 (expected '$2', got '$3')"
	fi
}

# t_ok <description> <command...>: the command must succeed.
t_ok() {
	local d=$1; shift
	if ("$@") >/dev/null 2>&1; then t_pass "$d"; else t_fail "$d"; fi
}

# t_no <description> <command...>: the command must fail.
t_no() {
	local d=$1; shift
	if ("$@") >/dev/null 2>&1; then t_fail "$d (did not fail)"; else t_pass "$d"; fi
}

t_done() { exit "$T_FAILED"; }
