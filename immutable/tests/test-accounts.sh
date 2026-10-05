#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/accounts.sh: account seed, merge of base-files' copy and check.
. "$(dirname "$0")/lib.sh"
T_NAME=accounts
die() { echo "FATAL: $*" >&2; exit 1; }
. "$REPO/immutable/accounts.sh"

seed=$T_TMP/seed root=$T_TMP/root
mkdir -p "$seed"
printf 'root:x:0:0::/root:/bin/sh\npolkitd:x:998:998::/:/bin/false\nsddm:x:997:997::/:/bin/false\n' >"$seed/passwd"
printf 'root:x:0:\npolkitd:x:998:\nsddm:x:997:\n' >"$seed/group"

t_ok "seed installs passwd and group" accounts_seed "$root" "$seed"
t_eq "seeded passwd is the seed" "$(cat "$seed/passwd")" "$(cat "$root/etc/passwd")"
t_no "seed without group refused" accounts_seed "$T_TMP/r2" "$T_TMP/nothing"

# base-files' copy, unpacked by xbps as .new-<version>, adds one entry.
printf 'root:x:0:0::/root:/bin/sh\nnewbase:x:50:50::/:/bin/false\n' >"$root/etc/passwd.new-0.147_1"
printf 'root:x:0:\nnewbase:x:50:\n' >"$root/etc/group.new-0.147_1"
accounts_merge_new "$root"
t_eq "merge appends only the missing base entry" \
	"$(printf '%s\nnewbase:x:50:50::/:/bin/false' "$(cat "$seed/passwd")")" "$(cat "$root/etc/passwd")"
t_eq "merge removes the .new copies" "" "$(find "$root/etc" -name '*.new-*')"
accounts_merge_new "$root"
t_eq "merge twice changes nothing" 4 "$(wc -l <"$root/etc/passwd")"

# A new package account gets a new number: allowed.
echo '_flatpak:x:996:996::/:/bin/false' >>"$root/etc/passwd"
echo '_flatpak:x:996:' >>"$root/etc/group"
t_ok "new accounts pass the check" accounts_check "$root" "$seed"

cp -a "$root" "$T_TMP/bad1"
sed -i 's/^polkitd:x:998:998/polkitd:x:995:995/' "$T_TMP/bad1/etc/passwd"
t_no "renumbered user fails the check" accounts_check "$T_TMP/bad1" "$seed"

cp -a "$root" "$T_TMP/bad2"
sed -i 's/^sddm:x:997:/sddm:x:990:/' "$T_TMP/bad2/etc/group"
t_no "renumbered group fails the check" accounts_check "$T_TMP/bad2" "$seed"

cp -a "$root" "$T_TMP/bad3"
sed -i '/^sddm:/d' "$T_TMP/bad3/etc/passwd"
t_no "missing seed account fails the check" accounts_check "$T_TMP/bad3" "$seed"

t_done
