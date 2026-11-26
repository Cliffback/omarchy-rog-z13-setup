#!/bin/bash
# Phase 2: asusd Service Fix

ASUSD_SERVICE="/usr/lib/systemd/system/asusd.service"
ASUSD_DROPIN_DIR="/etc/systemd/system/asusd.service.d"
ASUSD_DROPIN="$ASUSD_DROPIN_DIR/install.conf"

# Both aura devices (N-KEY 18c6 + keyboard 1a30) bind the same
# asus::kbd_backlight sysfs node.
AURA_FILES=(/etc/asusd/aura_18c6.ron /etc/asusd/aura_1a30.ron)

# True when every present aura config already says brightness: High.
aura_brightness_high() {
    local f
    for f in "${AURA_FILES[@]}"; do
        [[ -f $f ]] || continue
        grep -q 'brightness: High' "$f" || return 1
    done
}

phase2_check() {
    [[ -f "$ASUSD_SERVICE" ]] \
        && [[ -f "$ASUSD_DROPIN" ]] \
        && is_service_enabled asusd \
        && aura_brightness_high
}

phase2_run() {
    if [[ ! -f "$ASUSD_SERVICE" ]]; then
        warn "asusd.service not found — is asusctl installed? Skipping."
        return
    fi

    if [[ ! -f "$ASUSD_DROPIN" ]]; then
        info "Creating systemd drop-in for asusd [Install] section..."
        run_sudo mkdir -p "$ASUSD_DROPIN_DIR"
        run_sudo_tee "$ASUSD_DROPIN" '[Install]\nWantedBy=multi-user.target\n'
        success "Drop-in created."
    fi

    run_sudo systemctl daemon-reload
    run_sudo systemctl enable --now asusd
    success "asusd enabled and started."

    # Normalise both aura configs to brightness: High. Both devices (N-KEY
    # 18c6, keyboard 1a30) bind the same asus::kbd_backlight sysfs node. On
    # this asusd version the level is not applied at boot at all, and asusd
    # may write its in-memory config back on stop, so this only keeps max as
    # the default if asusd ever does apply it. The actual fix for the level
    # across reboot and hibernate is Phase 23's boot restore.
    local f
    for f in "${AURA_FILES[@]}"; do
        [[ -f $f ]] || continue
        grep -q 'brightness: High' "$f" && continue
        info "Setting aura brightness to High in $f..."
        run_sudo sed -i 's/brightness: \(Off\|Low\|Med\)/brightness: High/' "$f"
        success "$f → brightness: High"
    done
}
