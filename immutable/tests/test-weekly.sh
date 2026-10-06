#!/bin/bash
# shellcheck disable=SC2034 # T_NAME is read by lib.sh
# immutable/tools/weekly-release.sh: the version of the week.
. "$(dirname "$0")/lib.sh"
T_NAME=weekly
D77_SOURCED=1 . "$REPO/immutable/tools/weekly-release.sh"

t_eq "first release of the day" 20261011.1 "$(next_version 20261011)"
t_eq "older days do not count" 20261011.1 "$(next_version 20261011 20261006.1 20261005.2)"
t_eq "one past the day's highest" 20261011.3 "$(next_version 20261011 20261011.1 20261011.2 20261006.1)"
t_eq "numbers compared as numbers" 20261011.11 "$(next_version 20261011 20261011.9 20261011.10)"
t_eq "a version listed twice (here and published)" 20261011.2 "$(next_version 20261011 20261011.1 20261011.1)"
t_ok "publishing needs every check first" bash -c "grep -n 'run ' '$REPO/immutable/tools/weekly-release.sh' | grep -B10 'run publish' | grep -q 'run vm-failure-tests'"
t_done
