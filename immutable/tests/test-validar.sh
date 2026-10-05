#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the sourced code
# Functions of immutable/tools/validar-passo1.sh, without building anything.
. "$(dirname "$0")/lib.sh"
T_NAME=validar
D77_SOURCED=1 . "$REPO/immutable/tools/validar-passo1.sh"

# preflight: one line per problem, nothing when all is well.
r=$T_TMP/repo
mkdir -p "$r/immutable/keys"
KEY=$T_TMP/missing.key
t_ok "no key reported" grep -q 'no readable update key' <<<"$(preflight "$r")"
t_ok "no public key reported" grep -q 'no public key' <<<"$(preflight "$r")"
KEY=$T_TMP/update.key
echo key >"$KEY"
echo pub >"$r/$PUB"
t_eq "all well" "" "$(preflight "$r" | grep -v 'GB free')"
mkdir -p "$r/$SEED"
t_ok "existing account seed refused" grep -q 'account seed already exists' <<<"$(preflight "$r")"

# updater_checks: d77-update, the channel and the public key in the image.
img=$T_TMP/img
mkdir -p "$img/usr/bin" "$img/usr/share/d77"
printf '#!/bin/sh\n' >"$img/usr/bin/d77-update"
chmod 755 "$img/usr/bin/d77-update"
echo "CHANNEL=$CHANNEL" >"$img/usr/share/d77/update.conf"
echo pub >"$img/usr/share/d77/d77void-update.pub"
out=$(failed=0; updater_checks "$img" "$r/$PUB"; echo "failed=$failed")
t_eq "complete image passes" 0 "$(grep -c '^FAIL' <<<"$out")"
t_ok "complete image leaves failed=0" grep -q '^failed=0$' <<<"$out"
echo other >"$img/usr/share/d77/d77void-update.pub"
echo "CHANNEL=x86_64/niri" >"$img/usr/share/d77/update.conf"
chmod 644 "$img/usr/bin/d77-update"
out=$(failed=0; updater_checks "$img" "$r/$PUB"; echo "failed=$failed")
t_eq "three problems, three FAIL lines" 3 "$(grep -c '^FAIL' <<<"$out")"
t_ok "problems leave failed=1" grep -q '^failed=1$' <<<"$out"

# latest_version: the version latest.json points to.
echo '{"schema":1,"version":"20261005.2","arch":"x86_64","variant":"plasma"}' >"$T_TMP/latest.json"
t_eq "version read" 20261005.2 "$(latest_version "$T_TMP/latest.json")"
echo '{"schema":1}' >"$T_TMP/latest.json"
t_eq "no version, empty" "" "$(latest_version "$T_TMP/latest.json")"
t_eq "missing file, empty" "" "$(latest_version "$T_TMP/none.json")"

t_done
