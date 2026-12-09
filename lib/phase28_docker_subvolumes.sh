#!/bin/bash
# Phase 28: Docker and containerd on their own btrfs subvolumes
# Snapper snapshots of @ included /var/lib/docker and /var/lib/containerd, so
# deleting ~160 GB of Docker volumes on 2026-12-09 freed nothing: the snapshots
# still held it. Moving both into top-level @docker/@containerd subvolumes
# (like @log/@pkg) keeps them out of root snapshots.
# See docs/docker-btrfs-subvolumes.md.

DOCKER_SUBVOL_SCRIPT="$SCRIPT_DIR/scripts/btrfs-docker-subvolumes.sh"

phase28_check() {
    # Nothing to do without Docker, or when / isn't btrfs.
    [[ -d /var/lib/docker ]] || return 0
    [[ "$(findmnt -n -o FSTYPE /)" == btrfs ]] || return 0
    bash "$DOCKER_SUBVOL_SCRIPT" --check
}

phase28_run() {
    warn "Docker is stopped while it copies (minutes on a large image store)."
    run_sudo bash "$DOCKER_SUBVOL_SCRIPT"
    [[ $DRY_RUN -eq 1 ]] && return 0
    if bash "$DOCKER_SUBVOL_SCRIPT" --check; then
        success "@docker and @containerd mounted (fstab updated)"
    else
        error "Split did not complete; see the output above and docs/docker-btrfs-subvolumes.md"
    fi
}
