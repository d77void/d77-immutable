#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/d77-install-slot: generated grub.cfg.
. "$(dirname "$0")/lib.sh"
T_NAME=install-slot
D77_SOURCED=1 . "$REPO/immutable/d77-install-slot"

uuid=0a1b2c3d-1111-2222-3333-444455556666
cfg=$(APPEND='' write_grub_cfg "$uuid")
t_ok "loads grubenv" grep -q 'load_env' <<<"$cfg"
t_ok "slot defaults to A" grep -q 'if \[ -z "\$d77_slot" \]; then set d77_slot=A; fi' <<<"$cfg"
t_ok "finds the d77 partition by UUID" grep -q "search --no-floppy --fs-uuid --set=d77disk $uuid" <<<"$cfg"
t_eq "two menu entries" 2 "$(grep -c '^[[:space:]]*menuentry ' <<<"$cfg")"
t_eq "kernel line boots the grubenv slot" 2 \
	"$(grep -c "linux /slots/\$d77_slot/vmlinuz root=d77:UUID=$uuid d77.slot=\$d77_slot" <<<"$cfg")"
t_eq "factory entry adds d77.pristine" 1 "$(grep -c 'd77.pristine$' <<<"$cfg")"
t_ok "extra kernel arguments appended" grep -q 'loglevel=4 nomodeset' <<<"$(APPEND=nomodeset write_grub_cfg "$uuid")"
if command -v grub-script-check >/dev/null; then
	t_ok "grub-script-check accepts it" grub-script-check <<<"$cfg"
fi

t_done
