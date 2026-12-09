#!/bin/bash
set -euo pipefail

# Resolve script directory (works even when called via symlink)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SCRIPT_DIR

# Source shared utilities
source "$SCRIPT_DIR/lib/common.sh"

# Parse arguments (after sourcing common.sh which defines DRY_RUN default)
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

# Source all phases
source "$SCRIPT_DIR/lib/phase0_update.sh"
source "$SCRIPT_DIR/lib/phase1_kernel.sh"
source "$SCRIPT_DIR/lib/phase2_asusd.sh"
source "$SCRIPT_DIR/lib/phase2b_fan_curves.sh"
source "$SCRIPT_DIR/lib/phase3_hardware.sh"
source "$SCRIPT_DIR/lib/phase4_hyprland.sh"
source "$SCRIPT_DIR/lib/phase5_rogquick.sh"
source "$SCRIPT_DIR/lib/phase6_gaming.sh"
source "$SCRIPT_DIR/lib/phase7_mirrors.sh"
source "$SCRIPT_DIR/lib/phase8_ollama.sh"
source "$SCRIPT_DIR/lib/phase9_audio_eq.sh"
source "$SCRIPT_DIR/lib/phase10_thunderbolt_dock.sh"
source "$SCRIPT_DIR/lib/phase11_controller_gaming.sh"
source "$SCRIPT_DIR/lib/phase12_audio_routing.sh"
source "$SCRIPT_DIR/lib/phase13_hibernate_wake.sh"
source "$SCRIPT_DIR/lib/phase14_lychee.sh"
source "$SCRIPT_DIR/lib/phase15_orca_scaling.sh"
source "$SCRIPT_DIR/lib/phase16_bambu_scaling.sh"
source "$SCRIPT_DIR/lib/phase17_unreal_engine.sh"
source "$SCRIPT_DIR/lib/phase18_perforce.sh"
source "$SCRIPT_DIR/lib/phase19_chitubox.sh"
source "$SCRIPT_DIR/lib/phase20_amdgpu_display.sh"
source "$SCRIPT_DIR/lib/phase21_hibernation.sh"
source "$SCRIPT_DIR/lib/phase22_mt7925_sleep.sh"
source "$SCRIPT_DIR/lib/phase23_kbd_backlight_sleep.sh"
source "$SCRIPT_DIR/lib/phase24_llm_unload_hibernate.sh"
source "$SCRIPT_DIR/lib/phase25_hibernate_mode.sh"
source "$SCRIPT_DIR/lib/phase26_lid_hibernate.sh"
source "$SCRIPT_DIR/lib/phase27_hibernate_image_size.sh"
source "$SCRIPT_DIR/lib/phase28_docker_subvolumes.sh"

# Track state
NEEDS_REBOOT=0
DONE=()
SKIPPED=()

# ── Main ─────────────────────────────────────────────────────────────────

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║   ASUS ROG Flow Z13 (2025) — Linux Post-Install ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════╝${NC}"
if [[ $DRY_RUN -eq 1 ]]; then
    echo -e "${YELLOW}║              [DRY-RUN MODE]                      ║${NC}"
    echo -e "${YELLOW}║  No changes will be made — showing what would run ║${NC}"
fi
echo ""

require_not_root
ensure_sudo
trap cleanup_sudo EXIT

# ── Phase 0 & 1: System + Kernel (reboot boundary) ──────────────────────

run_phase() {
    local num="$1" name="$2" check_fn="$3" run_fn="$4"

    echo ""
    echo -e "${BOLD}── Phase $num: $name ──${NC}"

    if $check_fn; then
        success "Already done — skipping."
        SKIPPED+=("Phase $num: $name")
        return 1  # signals "was skipped"
    fi

    # Optional phaseN_describe: what the phase will do, shown before asking.
    local describe_fn="${check_fn%_check}_describe"
    if declare -F "$describe_fn" >/dev/null; then
        $describe_fn
    fi

    if ask_yn "Set up $name?"; then
        $run_fn
        DONE+=("Phase $num: $name")
        return 0  # signals "was run"
    else
        info "Skipped by user."
        SKIPPED+=("Phase $num: $name (user skipped)")
        return 1
    fi
}

# Phases 0–1 (may require reboot)
run_phase 0 "System Update"   phase0_check phase0_run || true
run_phase 1 "Kernel & Drivers" phase1_check phase1_run || true

# Reboot gate after Phase 1
if [[ $NEEDS_REBOOT -eq 1 ]]; then
    if [[ $DRY_RUN -eq 1 ]]; then
        info "[DRY-RUN] A reboot would be recommended here. Continuing to show remaining phases..."
    else
        echo ""
        warn "A reboot is recommended to apply kernel/system changes."
        warn "After rebooting, re-run this script — completed phases will be auto-skipped."
        echo ""
        if ask_yn "Reboot now?"; then
            info "Rebooting..."
            sudo reboot
        else
            info "Please reboot manually, then re-run: ./install.sh"
            exit 0
        fi
    fi
fi

# Phases 2–5 (no reboot needed)
run_phase 2 "asusd Service Fix"       phase2_check phase2_run || true
run_phase 2b "Fan Curves (leave to firmware)" phase2b_check phase2b_run || true
run_phase 3 "Hardware Support"         phase3_check phase3_run || true
run_phase 4 "Hyprland Configuration"   phase4_check phase4_run || true
run_phase 5 "ROG Quick TDP Menu"       phase5_check phase5_run || true
run_phase 6 "Gaming Tools (optional)" phase6_check phase6_run || true

run_phase 7 "CachyOS Mirror Optimization (optional)" phase7_check phase7_run || true
run_phase 8 "Ollama GPU Setup (optional)" phase8_check phase8_run || true
run_phase 9 "Audio Amplifier Gain (CS35L41)" phase9_check phase9_run || true
run_phase 10 "Thunderbolt Dock Fix (optional)" phase10_check phase10_run || true
run_phase 11 "Controller Gaming Trigger (optional)" phase11_check phase11_run || true
run_phase 12 "Audio Sink Routing" phase12_check phase12_run || true
run_phase 13 "Hibernate Wake Fix (optional)" phase13_check phase13_run || true
run_phase 14 "Lychee Slicer (optional)" phase14_check phase14_run || true
run_phase 15 "Orca Bambu Studio (optional)" phase15_check phase15_run || true
run_phase 16 "Bambu Studio (optional)" phase16_check phase16_run || true
run_phase 17 "Unreal Engine 5 (optional)" phase17_check phase17_run || true
run_phase 18 "Perforce (p4 + p4v)" phase18_check phase18_run || true
run_phase 19 "CHITUBOX Basic + ChituManager (optional)" phase19_check phase19_run || true
run_phase 20 "AMD Display Freeze Fix (DMCUB)" phase20_check phase20_run || true
run_phase 21 "Hibernation (optional)" phase21_check phase21_run || true
run_phase 22 "MT7925 Wi-Fi Hibernate Hook" phase22_check phase22_run || true
run_phase 23 "Keyboard Backlight Across Hibernate and Reboot" phase23_check phase23_run || true
run_phase 24 "Unload LLMs Before Hibernate" phase24_check phase24_run || true
run_phase 25 "Hibernate Power-off Mode (S5)" phase25_check phase25_run || true
run_phase 26 "Lid Close Hibernates" phase26_check phase26_run || true
run_phase 27 "Hibernation Image Size Cap" phase27_check phase27_run || true
run_phase 28 "Docker Out of Root Snapshots (btrfs, optional)" phase28_check phase28_run || true

# Reboot prompt for phases 2–28: boot-image rebuilds (any Limine change,
# phases 13/20/21) and amplifier firmware (phase 9) only apply after a reboot.
if [[ $NEEDS_REBOOT -eq 1 ]]; then
    echo ""
    if [[ $DRY_RUN -eq 1 ]]; then
        info "[DRY-RUN] A reboot would be offered here."
    else
        warn "A reboot is needed for boot-image or firmware changes made above."
        if ask_yn "Reboot now?"; then
            info "Rebooting..."
            sudo reboot
        else
            warn "Reboot before relying on those changes."
        fi
    fi
fi

# ── Summary ──────────────────────────────────────────────────────────────

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║                    Summary                       ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════╝${NC}"

if [[ ${#DONE[@]} -gt 0 ]]; then
    echo -e "${GREEN}Completed:${NC}"
    for item in "${DONE[@]}"; do
        echo -e "  ${GREEN}✓${NC} $item"
    done
fi

if [[ ${#SKIPPED[@]} -gt 0 ]]; then
    echo -e "${YELLOW}Skipped:${NC}"
    for item in "${SKIPPED[@]}"; do
        echo -e "  ${YELLOW}–${NC} $item"
    done
fi

echo ""
success "Setup complete. Enjoy your Z13!"
