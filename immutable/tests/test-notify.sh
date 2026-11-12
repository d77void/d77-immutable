#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the sourced code
# immutable/d77-update-notify and the d77-update runit service.
. "$(dirname "$0")/lib.sh"
T_NAME=notify
D77_SOURCED=1 . "$REPO/immutable/d77-update-notify"

D77_RUN=$T_TMP/run D77_DISK=$T_TMP/disk D77_NOTIFIED=$T_TMP/notified
mkdir -p "$D77_RUN" "$D77_DISK/slots/B"
shown=$T_TMP/shown
# shellcheck disable=SC2317,SC2329 # called by show
notify-send() { printf '%s\n' "$*" >>"$shown"; }
count() { [ -f "$shown" ] && wc -l <"$shown" || echo 0; }

t_eq "nothing to say, nothing shown" 0 "$(notify_once; count)"

echo 20261103.1 >"$D77_RUN/update-ready"
notify_once
t_ok "staged update announced" grep -q 'Update ready d77void 20261103.1 is installed. Restart' "$shown"
t_ok "as a normal notification" grep -q -- '-u normal' "$shown"
t_ok "that stays until closed" grep -q -- '-t 0' "$shown"
notify_once
t_eq "only once per session" 1 "$(count)"
echo 20261104.1 >"$D77_RUN/update-ready"
notify_once
t_eq "a newer staged version is announced again" 2 "$(count)"

printf '{\n  "schema": 1,\n  "version": "20261104.1",\n  "arch": "x86_64"\n}\n' >"$D77_DISK/slots/B/manifest.json"
rm "$D77_RUN/update-ready"; echo B >"$D77_RUN/update-failed"
notify_once
t_ok "failed update announced with its version" grep -q 'update to d77void 20261104.1 did not start correctly' "$shown"
t_ok "as a critical notification" grep -q -- '-u critical' "$shown"
notify_once
t_eq "failure also only once" 3 "$(count)"

rm "$D77_DISK/slots/B/manifest.json" "$D77_NOTIFIED"
: >"$shown"
notify_once
t_ok "failure without a manifest still announced" grep -q 'The update did not start correctly' "$shown"

# POLICY=check: a published version that was not downloaded.
rm -f "$D77_NOTIFIED" "$D77_RUN/update-failed" "$D77_RUN/update-ready"; : >"$shown"
echo 20261105.1 >"$D77_RUN/update-available"
notify_once
t_ok "available update announced" grep -q 'Update available d77void 20261105.1 is available' "$shown"
t_ok "with the command to download it" grep -qF 'sudo d77-update stage --now' "$shown"
t_ok "that also stays until closed" grep -q -- '-t 0' "$shown"
notify_once
t_eq "available also only once" 1 "$(count)"
echo 20261105.1 >"$D77_RUN/update-ready"; rm -f "$D77_NOTIFIED"; : >"$shown"
notify_once
t_no "not announced once it is staged" grep -q 'Update available' "$shown"
rm -f "$D77_RUN/update-available" "$D77_RUN/update-ready"

# The previous version running instead of the confirmed one.
rm -f "$D77_NOTIFIED"; : >"$shown"
mkdir -p "$D77_DISK/slots/A"
printf '{\n  "version": "20261012.1"\n}\n' >"$D77_DISK/slots/A/manifest.json"
printf '{\n  "version": "20261015.1"\n}\n' >"$D77_DISK/slots/B/manifest.json"
echo "A B" >"$D77_RUN/previous-version"
notify_once
t_ok "previous version in use announced" grep -q 'Previous version in use This computer started the previous version of d77void, 20261012.1, instead of the current one, 20261015.1. If you did not choose it in the startup menu, restart' "$shown"
t_ok "as a critical notification too" grep -q -- '-u critical' "$shown"
notify_once
t_eq "previous version also only once" 1 "$(count)"
rm -f "$D77_NOTIFIED" "$D77_DISK/slots/A/manifest.json"; : >"$shown"
notify_once
t_ok "without a manifest still announced" grep -q 'started the previous version instead of the current one, 20261015.1' "$shown"
rm -f "$D77_RUN/previous-version" "$D77_NOTIFIED"; : >"$shown"

# A notification that could not be shown is tried again next time.
rm -f "$D77_NOTIFIED"; : >"$shown"
# shellcheck disable=SC2317,SC2329
notify-send() { return 1; }
notify_once
t_no "not remembered when it could not be shown" test -s "$D77_NOTIFIED"

# Text with glob characters is shown as it is.
# shellcheck disable=SC2317,SC2329
notify-send() { printf '%s\n' "$*" >>"$shown"; }
: >"$shown"; rm -f "$D77_NOTIFIED" "$D77_RUN/update-failed"
echo '20261103.1*' >"$D77_RUN/update-ready"
( cd "$T_TMP" && touch 20261103.1-x && notify_once )
t_ok "no file name expansion in the text" grep -qF 'd77void 20261103.1* is installed' "$shown"

# The runit service stays idle outside a normal boot of an installed slot.
svc=$REPO/immutable/sv/d77-update/run
t_ok "service idles in the live session" grep -q "root=live:" "$svc"
t_ok "service idles in a factory boot" grep -q "d77.pristine" "$svc"
t_ok "service runs d77-update stage" grep -q '/usr/bin/d77-update stage' "$svc"
t_ok "every 6 hours" grep -q 'sleep 21600' "$svc"
t_eq "the first check 3 minutes after boot" "sleep 180" "$(grep -x '[[:space:]]*sleep 180' "$svc" | tr -d '\t')"
t_ok "and it waits only once per boot" grep -q 'update-service-started' "$svc"
t_eq "a failure is tried again in 10 minutes" "exec sleep 600" "$(grep -x 'exec sleep 600' "$svc")"
t_no "no leftover of the old 10 minute wait before the first check" grep -q 'sleep 600$' <(sed -n '/update-service-started \]/,/^fi/p' "$svc")

t_done
