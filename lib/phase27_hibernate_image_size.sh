#!/bin/bash
# Phase 27: Hibernation image size cap
# /sys/power/image_size defaults to 2/5 of RAM, ~52 GB here, and the images
# really were 50-54 GB. On 2026-12-05 and 12-07 a resume sat on a black screen
# after the LUKS prompt for minutes and was forced off, which destroys the
# image (the signature is cleared when loading starts). A 16 GiB cap makes the
# kernel drop page cache before writing, so less is written and read back.
# tmpfiles applies it at every boot; the phase also applies it now.
# See docs/hibernation.md "Slow or stuck resume".

HIBERNATE_IMAGE_SIZE_SRC="$SCRIPT_DIR/templates/tmpfiles.d/z13-hibernate-image-size.conf"
HIBERNATE_IMAGE_SIZE_DEST="/etc/tmpfiles.d/z13-hibernate-image-size.conf"

hibernate_image_size_target() {
    awk '$1 == "w" && $2 == "/sys/power/image_size" { print $NF }' "$HIBERNATE_IMAGE_SIZE_SRC"
}

phase27_check() {
    cmp -s "$HIBERNATE_IMAGE_SIZE_SRC" "$HIBERNATE_IMAGE_SIZE_DEST" \
        && [[ "$(cat /sys/power/image_size 2>/dev/null)" == "$(hibernate_image_size_target)" ]]
}

phase27_run() {
    local target
    target="$(hibernate_image_size_target)"
    info "Capping the hibernation image at $((target / 1024 / 1024 / 1024)) GiB (was $(( $(cat /sys/power/image_size) / 1024 / 1024 / 1024 )) GiB)..."
    run_sudo install -Dm644 "$HIBERNATE_IMAGE_SIZE_SRC" "$HIBERNATE_IMAGE_SIZE_DEST"
    run_sudo systemd-tmpfiles --create "$HIBERNATE_IMAGE_SIZE_DEST"
    success "Installed $HIBERNATE_IMAGE_SIZE_DEST and applied it"

    info "Check: cat /sys/power/image_size   (expect $target)"
    info "After the next hibernate and resume:"
    info "  journalctl -b -k | grep 'Allocated .* kbytes'   (expect about 16 GB, not 54)"
}
