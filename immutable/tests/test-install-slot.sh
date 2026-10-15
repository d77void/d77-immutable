#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/d77-install-slot: generated grub.cfg.
. "$(dirname "$0")/lib.sh"
T_NAME=install-slot
D77_SOURCED=1 . "$REPO/immutable/d77-install-slot"

uuid=0a1b2c3d-1111-2222-3333-444455556666
cfg=$(APPEND='' write_grub_cfg "$uuid")
t_ok "loads grubenv" grep -q 'load_env' <<<"$cfg"
# Read from grub.cfg's own directory, so that another GRUB loading it with
# configfile (Libreboot's, whose $prefix is its ROM) still finds them.
t_ok "grubenv read from grub.cfg's directory" grep -q '^[[:space:]]*load_env -f \$d77cfg/grubenv$' <<<"$cfg"
t_ok "which is \$config_directory" grep -q '^[[:space:]]*set d77cfg=\$config_directory$' <<<"$cfg"
t_ok "or \$prefix in a GRUB without it" grep -q 'if \[ -z "\$d77cfg" \]; then set d77cfg=\$prefix; fi' <<<"$cfg"
t_no "nothing else read from \$prefix" grep -q '\$prefix' \
	<<<"$(grep -v '^[[:space:]]*#' <<<"$cfg" | grep -v 'set d77cfg=\$prefix')"
t_ok "theme from there too" grep -q 'set theme=\$d77cfg/themes/' <<<"$cfg"
t_ok "slot defaults to A" grep -q 'if \[ -z "\$d77_slot" \]; then set d77_slot=A; fi' <<<"$cfg"
t_ok "finds the d77 partition by UUID" grep -q "search --no-floppy --fs-uuid --set=d77disk $uuid" <<<"$cfg"
t_eq "three menu entries" 3 "$(grep -c '^[[:space:]]*menuentry ' <<<"$cfg")"
# Single try (decision 6): d77_try boots once, is cleared and saved before
# booting, and d77_trying records it for the boot-ok service.
t_ok "a try is taken from d77_try" grep -q 'set d77_boot=\$d77_try' <<<"$cfg"
t_ok "the try is recorded in d77_trying" grep -q 'set d77_trying=\$d77_try' <<<"$cfg"
t_ok "the try is cleared before booting" grep -q '^[[:space:]]*set d77_try=$' <<<"$cfg"
t_ok "and saved to the same grubenv" grep -q 'save_env -f \$d77cfg/grubenv d77_try d77_trying' <<<"$cfg"
t_ok "otherwise the confirmed slot boots" grep -q 'set d77_boot=\$d77_slot' <<<"$cfg"
t_eq "default entry boots d77_boot" 1 \
	"$(grep -c "linux /slots/\$d77_boot/vmlinuz root=d77:UUID=$uuid .* d77.slot=\$d77_boot$" <<<"$cfg")"
t_eq "factory entry: confirmed slot with d77.pristine" 1 \
	"$(grep -c 'linux /slots/\$d77_slot/vmlinuz .* d77.slot=\$d77_slot d77.pristine$' <<<"$cfg")"
t_ok "the other slot is computed" grep -q 'if \[ "\$d77_slot" = A \]; then set d77_other=B; else set d77_other=A; fi' <<<"$cfg"
t_ok "previous version only with a manifest in the other slot" \
	grep -q 'if \[ -f (\$d77disk)/slots/\$d77_other/manifest.json \]; then' <<<"$cfg"
t_eq "previous version boots the other slot" 1 \
	"$(grep -c 'linux /slots/\$d77_other/vmlinuz .* d77.slot=\$d77_other$' <<<"$cfg")"
t_ok "extra kernel arguments appended" grep -q 'loglevel=4 nomodeset' <<<"$(APPEND=nomodeset write_grub_cfg "$uuid")"
if command -v grub-script-check >/dev/null; then
	t_ok "grub-script-check accepts it" grub-script-check <<<"$cfg"
fi

# refresh-grub-cfg: an installed grub.cfg rewritten by a newer version.
t_ok "UUID recorded in grub.cfg" grep -qx "# d77-uuid: $uuid" <<<"$cfg"
t_ok "extra arguments recorded too" grep -qx "# d77-append: nomodeset" <<<"$(APPEND=nomodeset write_grub_cfg "$uuid")"
g=$T_TMP/grub; mkdir -p "$g"
# A grub.cfg from before the recorded lines: settings from its default entry.
APPEND=nomodeset write_grub_cfg "$uuid" | grep -v '^# d77-' >"$g/grub.cfg"
t_eq "old grub.cfg: UUID and arguments read from its entry" "$uuid nomodeset" "$(grub_cfg_settings "$g/grub.cfg")"
cp "$g/grub.cfg" "$T_TMP/before"
t_eq "old grub.cfg is replaced" updated "$( (APPEND=''; refresh_grub_cfg "$g") 2>&1)"
t_eq "by this version's, same UUID and arguments" "$(APPEND=nomodeset write_grub_cfg "$uuid")" "$(cat "$g/grub.cfg")"
t_ok "the old one kept as grub.cfg.old" cmp -s "$T_TMP/before" "$g/grub.cfg.old"
t_no "no grub.cfg.new left" test -e "$g/grub.cfg.new"
t_eq "new grub.cfg: settings from its recorded lines" "$uuid nomodeset" "$(grub_cfg_settings "$g/grub.cfg")"
t_eq "a second run changes nothing" unchanged "$( (refresh_grub_cfg "$g") 2>&1)"
APPEND='' write_grub_cfg "$uuid" | grep -v '^# d77-' >"$g/grub.cfg"
t_eq "no extra arguments read as none" "$uuid " "$(grub_cfg_settings "$g/grub.cfg")"
echo 'menuentry "something else" { linux /vmlinuz root=/dev/sda1 }' >"$g/grub.cfg"
cp "$g/grub.cfg" "$T_TMP/before"
t_no "a grub.cfg that is not ours is refused" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-install-slot'; refresh_grub_cfg '$g'"
t_ok "and left as it was" cmp -s "$T_TMP/before" "$g/grub.cfg"
t_no "no grub.cfg.new left after a refusal" test -e "$g/grub.cfg.new"
if command -v grub-script-check >/dev/null; then
	APPEND='' write_grub_cfg "$uuid" >"$g/grub.cfg"
	cp "$g/grub.cfg" "$T_TMP/before"
	# A version whose grub.cfg is broken never replaces a working one.
	t_no "a broken new grub.cfg is refused" bash -c "D77_SOURCED=1 . '$REPO/immutable/d77-install-slot'
		write_grub_cfg() { echo 'if [ x = x ]; then'; }; refresh_grub_cfg '$g'"
	t_ok "and the working one is kept" cmp -s "$T_TMP/before" "$g/grub.cfg"
	t_no "with no grub.cfg.new left" test -e "$g/grub.cfg.new"
fi

# write_slot_manifest: the installed slot's record, like d77-update's.
slot=$T_TMP/slot img=$T_TMP/img
mkdir -p "$slot" "$img/usr/lib"
echo image >"$slot/root.sqfs"
printf 'NAME="d77void"\nIMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261005.2"\n' >"$img/usr/lib/d77void-os-release"
write_slot_manifest "$slot" "$img"
m=$slot/manifest.json
t_eq "manifest version" 20261005.2 "$(jq -r .version "$m")"
t_eq "manifest variant" plasma "$(jq -r .variant "$m")"
t_eq "manifest schema" 1 "$(jq -r .schema "$m")"
t_eq "manifest size" "$(stat -c %s "$slot/root.sqfs")" "$(jq -r .files.root.size "$m")"
t_eq "manifest sha256" "$(sha256sum "$slot/root.sqfs" | cut -d' ' -f1)" "$(jq -r .files.root.sha256 "$m")"
t_no "no .new left behind" test -e "$m.new"
rm -f "$m"; : >"$img/usr/lib/d77void-os-release"
write_slot_manifest "$slot" "$img" 2>/dev/null
t_no "no version in the image, no manifest" test -e "$m"

t_done
