#!/bin/bash
# Phase 23: Keyboard backlight across hibernate and reboot
#
# Remembers the last NON-ZERO keyboard backlight level in
# /var/lib/z13/kbd-backlight/<led> and restores it after hibernate and at
# boot; with no remembered level it uses max_brightness (3/High). 0 is treated
# as transient (Omarchy's lock screen blanks the keyboard) and never saved.
#
# Root cause: Omarchy's sleep hook zeroed the LED before hibernate and never
# restored it, and the lock-screen blank meant the old save recorded 0;
# systemd-backlight then saved 0 at shutdown and restored 0 at every boot.
#
# - templates/z13-kbd-backlight -> /usr/local/bin/z13-kbd-backlight (helper)
# - templates/keyboard-backlight-sleep ->
#   /usr/lib/systemd/system-sleep/keyboard-backlight. Same path as Omarchy's
#   hook on purpose: systemd-sleep runs hooks in parallel and systemd 262 has
#   no /etc/systemd/system-sleep/ override directory. Omarchy's migration
#   1788662350 leaves a root-owned customised copy alone; if an Omarchy update
#   reinstalls its version, this phase's check fails and a re-run puts ours back.
# - templates/systemd/system/z13-kbd-backlight.service: boot-restore, after
#   systemd-backlight, adopting its saved value when newer and non-zero.

KBD_SLEEP_HOOK_SRC="$SCRIPT_DIR/templates/keyboard-backlight-sleep"
KBD_SLEEP_HOOK_DEST="/usr/lib/systemd/system-sleep/keyboard-backlight"
KBD_HELPER_SRC="$SCRIPT_DIR/templates/z13-kbd-backlight"
KBD_HELPER_DEST="/usr/local/bin/z13-kbd-backlight"
KBD_UNIT_SRC="$SCRIPT_DIR/templates/systemd/system/z13-kbd-backlight.service"
KBD_UNIT_DEST="/etc/systemd/system/z13-kbd-backlight.service"

phase23_check() {
    cmp -s "$KBD_SLEEP_HOOK_SRC" "$KBD_SLEEP_HOOK_DEST" \
        && cmp -s "$KBD_HELPER_SRC" "$KBD_HELPER_DEST" \
        && cmp -s "$KBD_UNIT_SRC" "$KBD_UNIT_DEST" \
        && is_service_enabled z13-kbd-backlight
}

phase23_run() {
    info "Installing the keyboard backlight helper, sleep hook and boot unit..."
    run_sudo install -Dm755 "$KBD_HELPER_SRC" "$KBD_HELPER_DEST"
    run_sudo install -Dm755 "$KBD_SLEEP_HOOK_SRC" "$KBD_SLEEP_HOOK_DEST"
    run_sudo install -Dm644 "$KBD_UNIT_SRC" "$KBD_UNIT_DEST"
    run_sudo systemctl daemon-reload
    info "Enabling z13-kbd-backlight.service; this runs boot-restore now, so with no"
    info "  remembered level the keyboard goes to max (3) during install. That is expected."
    run_sudo systemctl enable --now z13-kbd-backlight.service
    success "Installed $KBD_HELPER_DEST, $KBD_SLEEP_HOOK_DEST (replaces Omarchy's hook) and $KBD_UNIT_DEST"

    info "Remembered level (last non-zero): /var/lib/z13/kbd-backlight/<led>; missing state falls back to max_brightness"
    info "Logs: journalctl -b -t z13-kbd-backlight -t kbd-backlight-sleep"
    info "  expect 'restore: asus::kbd_backlight=N now=N' after hibernate and at boot"
}
