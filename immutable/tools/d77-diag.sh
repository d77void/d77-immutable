#!/bin/sh
# Development only: run inside a d77void Immutable session on real hardware
# (sh ~/d77-diag.sh); writes ~/d77-diag.txt to read back from the stick.
# Covers the session runtime dir and audio stack, and the first-boot
# Flatpak service.

out="$HOME/d77-diag.txt"
section() { printf '\n===== %s\n' "$*"; }
{
	section date; date
	section cmdline; cat /proc/cmdline
	section id; id
	section env; env | grep -E '^(XDG_|DBUS_|WAYLAND|DISPLAY)' | sort
	section "run/user"; ls -la /run/user/ /run/user/* 2>&1
	section "loginctl sessions"; loginctl list-sessions 2>&1
	section "loginctl user"; loginctl show-user "$(id -u)" 2>&1
	section "loginctl session"; loginctl show-session "$XDG_SESSION_ID" 2>&1
	section processes; ps -eo pid,user,args | grep -E 'elogind|pipewire|wireplumber|dbus-daemon|rtkit' | grep -v grep
	section "autostart"; ls -la /etc/xdg/autostart/ | grep -iE 'pipewire|wireplumber'
	section "wpctl status"; wpctl status 2>&1
	section "pactl info"; pactl info 2>&1
	section "aplay -l"; aplay -l 2>&1
	section "firstboot service"; sudo sv status d77-firstboot-flatpak 2>&1
	section "firstboot log"; sudo tail -30 /var/log/d77-firstboot-flatpak/current 2>&1
	section "flatpak"; flatpak list 2>&1
	section "network"; ip -br addr 2>&1; ip route 2>&1; cat /etc/resolv.conf 2>&1
	section "dmesg tail"; sudo dmesg 2>&1 | tail -40
} > "$out" 2>&1
echo "Written to $out"
