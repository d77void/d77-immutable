#!/bin/sh
# root=d77:<device> (UUID=, LABEL=, PARTUUID= or /dev/...) names the d77
# partition holding the slots; d77-mount-root.sh composes the root from it.

[ -z "$root" ] && root=$(getarg root=)
[ "${root%%:*}" = "d77" ] || return 0

d77dev=$(label_uuid_to_dev "${root#d77:}")
echo "$d77dev" > /tmp/d77.dev
# shellcheck disable=SC2034 # read by dracut after this hook
rootok=1
info "d77: root on the image in $(getarg d77.slot=) on $d77dev"

wait_for_dev -n "$d77dev"
