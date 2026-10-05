#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/d77-calamares: locale settings check.
. "$(dirname "$0")/lib.sh"
T_NAME=calamares
D77_SOURCED=1 . "$REPO/immutable/d77-calamares"

avail=$'C\nC.utf8\nPOSIX\nde_DE.utf8\nen_US.utf8\npt_PT.utf8'
check() { check_locales "$@" <<<"$avail"; }

all=(LANG=de_DE.UTF-8 LC_NUMERIC=pt_PT.UTF-8 LC_TIME=pt_PT.UTF-8 LC_MONETARY=pt_PT.UTF-8
	LC_PAPER=pt_PT.UTF-8 LC_NAME=pt_PT.UTF-8 LC_ADDRESS=pt_PT.UTF-8 LC_TELEPHONE=pt_PT.UTF-8
	LC_MEASUREMENT=pt_PT.UTF-8 LC_IDENTIFICATION=pt_PT.UTF-8)
t_eq "all ten categories kept" "$(printf '%s\n' "${all[@]}")" "$(check "${all[@]}")"
t_eq "LANG alone is enough" LANG=en_US.UTF-8 "$(check LANG=en_US.UTF-8)"
t_eq "empty categories are dropped" LANG=en_US.UTF-8 "$(check LANG=en_US.UTF-8 LC_TIME= LC_PAPER=)"
t_eq "extra standard category accepted" "$(printf 'LANG=en_US.UTF-8\nLC_MESSAGES=de_DE.UTF-8')" \
	"$(check LANG=en_US.UTF-8 LC_MESSAGES=de_DE.UTF-8)"
t_no "missing LANG refused" check LC_TIME=pt_PT.UTF-8
t_no "empty LANG refused" check LANG= LC_TIME=pt_PT.UTF-8
t_no "unknown category refused" check LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
t_no "repeated category refused" check LANG=en_US.UTF-8 LANG=de_DE.UTF-8
t_no "locale absent from the image refused" check LANG=fr_FR.UTF-8
t_no "unsafe value refused" check 'LANG=en_US.UTF-8;rm'
t_no "no settings refused" check

t_done
