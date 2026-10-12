#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the sourced code
# immutable/d77-etc-diff: what differs in /etc from the image.
. "$(dirname "$0")/lib.sh"
T_NAME=etc-diff
D77_SOURCED=1 . "$REPO/immutable/d77-etc-diff"

D77_UPPER=$T_TMP/upper D77_IMAGE=$T_TMP/image D77_ETC=$T_TMP/etc
mkdir -p "$D77_UPPER/sddm.conf.d" "$D77_IMAGE/sddm.conf.d" "$D77_ETC/sddm.conf.d"
# The image, and /etc as the overlay shows it (image + upper).
echo image >"$D77_IMAGE/sddm.conf.d/10-d77.conf"
echo image >"$D77_IMAGE/hostname"
echo kept >"$D77_IMAGE/locale.conf"
printf 'root:x:0:0::/root:/bin/sh\n' >"$D77_IMAGE/passwd"
echo dropme >"$D77_IMAGE/removed.conf"
ln -s target "$D77_IMAGE/link"
cp -a "$D77_IMAGE/." "$D77_ETC/"
# The upper: a change, an addition, the accounts, a removal (marked), a
# copy identical to the image and a link pointing elsewhere.
echo mine >"$D77_UPPER/sddm.conf.d/10-d77.conf"; cp "$D77_UPPER/sddm.conf.d/10-d77.conf" "$D77_ETC/sddm.conf.d/"
echo new >"$D77_UPPER/my.conf"; cp "$D77_UPPER/my.conf" "$D77_ETC/"
printf 'root:x:0:0::/root:/bin/sh\nanon:x:1000:1000::/home/anon:/bin/bash\n' >"$D77_UPPER/passwd"; cp "$D77_UPPER/passwd" "$D77_ETC/"
: >"$D77_UPPER/removed.conf"; rm "$D77_ETC/removed.conf"
cp -a "$D77_IMAGE/locale.conf" "$D77_UPPER/locale.conf"
ln -s elsewhere "$D77_UPPER/link"
# Whiteouts are 0:0 character devices only root can create: a marker here.
# shellcheck disable=SC2317,SC2329 # called by kind
is_whiteout() { [ "$(basename "$1")" = removed.conf ]; }

list=$(cmd_list 2>/dev/null)
t_ok "changed file listed" grep -qx 'changed  sddm.conf.d/10-d77.conf' <<<"$list"
t_ok "added file listed" grep -qx 'added    my.conf' <<<"$list"
t_ok "removed file listed" grep -qx 'deleted  removed.conf' <<<"$list"
t_ok "changed link listed" grep -qx 'changed  link' <<<"$list"
t_ok "accounts marked as expected" grep -qx 'changed  passwd  (accounts, expected)' <<<"$list"
t_no "a copy identical to the image is not listed" grep -q 'locale.conf' <<<"$list"
t_no "unchanged image files are not listed" grep -q 'hostname' <<<"$list"

show=$(cmd_show sddm.conf.d/10-d77.conf)
t_ok "a change is shown as a diff, image first" grep -qx -- '-image' <<<"$show"
t_ok "and this system's lines" grep -qx -- '+mine' <<<"$show"
t_eq "an absolute path works too" "$show" "$(cmd_show "$D77_ETC/sddm.conf.d/10-d77.conf")"
t_ok "added file explained" grep -q 'not in the image' <<<"$(cmd_show my.conf)"
t_ok "unchanged file explained" grep -q 'same as in the image' <<<"$(cmd_show hostname)"
t_no "paths outside /etc refused" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-etc-diff'; rel ../shadow"

# --reset, as root (id faked): through /etc, never in the upper.
# shellcheck disable=SC2317,SC2329 # called by cmd_reset
id() { echo 0; }
cmd_reset sddm.conf.d/10-d77.conf >/dev/null
t_eq "changed file back to the image's" image "$(cat "$D77_ETC/sddm.conf.d/10-d77.conf")"
t_eq "the upper is not touched" mine "$(cat "$D77_UPPER/sddm.conf.d/10-d77.conf")"
cmd_reset my.conf >/dev/null
t_no "added file removed" test -e "$D77_ETC/my.conf"
cmd_reset removed.conf >/dev/null
t_eq "removed file restored from the image" dropme "$(cat "$D77_ETC/removed.conf" 2>/dev/null)"
t_no "accounts are never reset" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-etc-diff'; D77_UPPER='$D77_UPPER' D77_IMAGE='$D77_IMAGE' D77_ETC='$D77_ETC'; id() { echo 0; }; cmd_reset passwd"
t_ok "and the users are still there" grep -q '^anon:' "$D77_ETC/passwd"
printf 'UUID=1234 /boot/efi vfat defaults 0 2\n' >"$D77_ETC/fstab"
t_no "fstab is never reset" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-etc-diff'; D77_UPPER='$D77_UPPER' D77_IMAGE='$D77_IMAGE' D77_ETC='$D77_ETC'; id() { echo 0; }; cmd_reset fstab"
t_ok "and keeps the ESP line" grep -q '/boot/efi' "$D77_ETC/fstab"
unset -f id
t_no "reset needs root" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-etc-diff'; D77_UPPER='$D77_UPPER' D77_IMAGE='$D77_IMAGE' D77_ETC='$D77_ETC'; id() { echo 1000; }; cmd_reset hostname"

t_done
