#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the sourced code
# immutable/dracut/90d77-immutable/d77-etc-lib.sh: the persistent /etc kept in
# step with a new image (decision 8 of PLANO.md).
. "$(dirname "$0")/lib.sh"
T_NAME=etc
. "$REPO/immutable/dracut/90d77-immutable/d77-etc-lib.sh"

# d77_etc_dedup: copies identical to the image's leave the upper.
img=$T_TMP/img up=$T_TMP/up
mkdir -p "$img/sddm.conf.d" "$img/default" "$up/sddm.conf.d" "$up/default"
echo same >"$img/hostname";          echo same >"$up/hostname"
echo image >"$img/locale.conf";      echo mine >"$up/locale.conf"
echo same >"$img/sudo.conf";         echo same >"$up/sudo.conf"; chmod 600 "$up/sudo.conf"
echo only-mine >"$up/my.conf"
echo same >"$img/sddm.conf.d/a.conf"; echo same >"$up/sddm.conf.d/a.conf"
echo target >"$img/default/target";  ln -s target "$img/default/link"
echo target >"$up/default/link"
d77_etc_dedup "$up" "$img"
t_no "identical file removed" test -e "$up/hostname"
t_ok "changed file kept" test -e "$up/locale.conf"
t_ok "same content, other mode, kept" test -e "$up/sudo.conf"
t_ok "file the image lacks kept" test -e "$up/my.conf"
t_no "identical file in a subdirectory removed" test -e "$up/sddm.conf.d/a.conf"
t_ok "never compared against a symlink" test -e "$up/default/link"
echo same >"$up/hostname"; : >"$up/.d77-no-dedup"
d77_etc_dedup "$up" "$img"
t_ok ".d77-no-dedup turns it off" test -e "$up/hostname"
t_ok "missing upper is fine" d77_etc_dedup "$T_TMP/none" "$img"

# d77_etc_drop_supervise: runit runtime state the image moved to /run.
img=$T_TMP/simg up=$T_TMP/sup
mkdir -p "$img/sv/guard/log" "$img/sv/other" "$up/sv/guard/supervise" "$up/sv/guard/log/supervise" "$up/sv/other/supervise"
ln -s /run/runit/supervise.guard "$img/sv/guard/supervise"
ln -s /run/runit/supervise.guard-log "$img/sv/guard/log/supervise"
mkdir -p "$img/sv/other/supervise"
echo 1 >"$up/sv/guard/supervise/pid"; echo 1 >"$up/sv/guard/log/supervise/pid"; echo 1 >"$up/sv/other/supervise/pid"
echo mine >"$up/sv/guard/run"
d77_etc_drop_supervise "$up" "$img"
t_no "supervise state removed where the image links to /run" test -e "$up/sv/guard/supervise"
t_no "and the log service's too" test -e "$up/sv/guard/log/supervise"
t_ok "kept where the image has a real directory" test -e "$up/sv/other/supervise/pid"
t_ok "the service's own files are kept" test -e "$up/sv/guard/run"
t_ok "no sv in the upper is fine" d77_etc_drop_supervise "$T_TMP/none" "$img"

# d77_merge_accounts: new system accounts reach the persistent files.
img=$T_TMP/aimg etc=$T_TMP/aetc
mkdir -p "$img" "$etc"
cat >"$img/passwd" <<'P'
root:x:0:0:root:/root:/bin/bash
polkitd:x:993:993::/var/empty:/bin/false
avahi:x:23:23::/var/empty:/bin/false
newd:x:985:985::/var/empty:/bin/false
clash:x:1000:1000::/var/empty:/bin/false
P
cat >"$img/group" <<'G'
root:x:0:
polkitd:x:993:
newd:x:985:
G
printf 'root:*:1::::::\npolkitd:!:1::::::\nnewd:!:1::::::\nclash:!:1::::::\n' >"$img/shadow"
printf 'root:::\npolkitd:!::\nnewd:!::\n' >"$img/gshadow"
# The user's files: root's shell changed, a user, no trailing newline.
printf 'root:x:0:0:root:/root:/bin/zsh\npolkitd:x:993:993::/var/empty:/bin/false\nanon:x:1000:1000::/home/anon:/bin/bash' >"$etc/passwd"
printf 'root:x:0:\npolkitd:x:993:\nanon:x:1000:\n' >"$etc/group"
printf 'root:hash:1::::::\npolkitd:!:1::::::\nanon:hash:1::::::\n' >"$etc/shadow"
printf 'root:::\npolkitd:!::\nanon:!::\n' >"$etc/gshadow"
d77_merge_accounts "$img" "$etc" "$etc" 2>"$T_TMP/warn"
t_ok "new account added" grep -qx 'newd:x:985:985::/var/empty:/bin/false' "$etc/passwd"
t_ok "missing old account added" grep -qx 'avahi:x:23:23::/var/empty:/bin/false' "$etc/passwd"
t_ok "user entry kept, line not joined" grep -qx 'anon:x:1000:1000::/home/anon:/bin/bash' "$etc/passwd"
t_ok "changed entry never rewritten" grep -qx 'root:x:0:0:root:/root:/bin/zsh' "$etc/passwd"
t_eq "each account once" 1 "$(grep -c '^polkitd:' "$etc/passwd")"
t_no "number already used is not added" grep -q '^clash:' "$etc/passwd"
t_ok "and is reported" grep -q 'clash: number 1000 is used by anon' "$T_TMP/warn"
t_ok "new group added" grep -qx 'newd:x:985:' "$etc/group"
t_ok "shadow entry for the new account" grep -qx 'newd:!:1::::::' "$etc/shadow"
t_no "no shadow entry for the refused account" grep -q '^clash:' "$etc/shadow"
t_ok "user's password hash kept" grep -qx 'anon:hash:1::::::' "$etc/shadow"
t_ok "gshadow entry for the new group" grep -qx 'newd:!::' "$etc/gshadow"
before=$(cat "$etc/passwd" "$etc/group" "$etc/shadow" "$etc/gshadow")
d77_merge_accounts "$img" "$etc" "$etc" 2>/dev/null
t_eq "a second boot changes nothing" "$before" "$(cat "$etc/passwd" "$etc/group" "$etc/shadow" "$etc/gshadow")"

# Only files in the upper are merged: otherwise the image's is in use.
up=$T_TMP/aup etc2=$T_TMP/aetc2
mkdir -p "$up" "$etc2"
cp "$img/passwd" "$etc2/passwd"; head -n 2 "$img/group" >"$etc2/group"
d77_merge_accounts "$img" "$etc2" "$up" 2>/dev/null
t_eq "no upper copy, group untouched" 2 "$(wc -l <"$etc2/group")"

t_done
