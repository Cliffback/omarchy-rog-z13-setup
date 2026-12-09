#!/usr/bin/env bash
# Move /var/lib/docker and /var/lib/containerd into their own top-level btrfs
# subvolumes (@docker, @containerd), like @log and @pkg. Snapper's root
# snapshots then skip them, so removing images and volumes frees space at once
# instead of staying pinned by old snapshots.
#
#   sudo scripts/btrfs-docker-subvolumes.sh            # migrate (idempotent)
#   sudo scripts/btrfs-docker-subvolumes.sh --check    # exit 0 if already split
#
# Copies with reflinks, so data is not duplicated, but every cloned extent
# costs metadata: refuses to start with under 30 GiB unallocated. Docker is
# stopped during the copy. Leaves /var/lib/{docker,containerd}.old for you to
# delete after checking the containers. See docs/docker-btrfs-subvolumes.md.
set -euo pipefail

NAMES=(containerd docker)   # mount order: containerd first, docker uses it
MIN_UNALLOC_GIB=30

is_split() {
    local name src
    for name in "${NAMES[@]}"; do
        src=$(findmnt -n -o SOURCE --target "/var/lib/$name" 2>/dev/null || true)
        [[ $src == *"[/@$name]" ]] || return 1
    done
}

if [[ ${1:-} == --check ]]; then is_split; exit; fi
[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }

if is_split; then echo "already split: @docker and @containerd are mounted"; exit 0; fi
[[ $(findmnt -n -o FSTYPE /) == btrfs ]] || { echo "/ is not btrfs" >&2; exit 1; }
[[ $(findmnt -n -o FSROOT /) == /@ ]] || { echo "root is not the @ subvolume" >&2; exit 1; }

UUID=$(findmnt -n -o UUID /)
# Same options as the root fstab line, without its subvol.
OPTS=$(findmnt --fstab -n -o OPTIONS / | tr ',' '\n' | grep -vE '^subvol(id)?=' | paste -sd,)

unalloc=$(btrfs filesystem usage -b / | awk '/Device unallocated/{print $3}')
if (( unalloc < MIN_UNALLOC_GIB * 1024 * 1024 * 1024 )); then
    echo "only $((unalloc / 1024 / 1024 / 1024)) GiB unallocated on /, need ${MIN_UNALLOC_GIB}+." >&2
    echo "Free some first: delete old snapper snapshots, then" >&2
    echo "  for u in 0 5 10 25 40; do sudo btrfs balance start -dusage=\$u /; done" >&2
    exit 1
fi

echo "== stopping docker + containerd"
systemctl stop docker.socket docker.service containerd.service 2>/dev/null || true

# Container rootfs overlays can stay mounted after the daemon stops.
findmnt -rn -o TARGET | grep -E '^/var/lib/(docker|containerd)/' | sort -r | while read -r m; do
    echo "unmounting stale $m"; umount "$m" || umount -l "$m"
done

top=$(mktemp -d /run/btrfs-top.XXXX)
mount -o subvolid=5 "UUID=$UUID" "$top"
restart() { systemctl reset-failed docker.service containerd.service 2>/dev/null || true
            systemctl start containerd.service docker.socket docker.service || true; }
trap 'umount "$top" 2>/dev/null; rmdir "$top" 2>/dev/null; restart' EXIT

for name in "${NAMES[@]}"; do
    src=/var/lib/$name
    sv=$top/@$name
    if [[ ! -d $src ]]; then echo "$src does not exist, skipping"; continue; fi
    if mountpoint -q "$src"; then echo "$src is already a mount, skipping"; continue; fi
    # A partial subvolume from an interrupted run.
    if [[ -e $sv ]]; then echo "removing partial @$name"; btrfs subvolume delete "$sv"; fi

    echo "== $src -> @$name"
    btrfs subvolume create "$sv"
    # Copy from the top-level mount so source and target are on one mount
    # (reflink works) and no container overlay is in the way.
    cp -a --reflink=always "$top/@/var/lib/$name/." "$sv/"
    mv "$src" "$src.old"
    mkdir "$src"
    chmod --reference="$src.old" "$src"
    grep -q "subvol=/@$name\b" /etc/fstab ||
        printf 'UUID=%s\t%s\tbtrfs\t%s,subvol=/@%s\t0 0\n' "$UUID" "$src" "$OPTS" "$name" >> /etc/fstab
    mountpoint -q "$src" || mount "$src"
done
systemctl daemon-reload

# restart runs from the EXIT trap
trap 'umount "$top" 2>/dev/null; rmdir "$top" 2>/dev/null' EXIT
restart
sleep 5
for name in "${NAMES[@]}"; do findmnt "/var/lib/$name" || true; done
docker ps -a --format '{{.Names}}\t{{.Status}}' || true
docker volume ls -q 2>/dev/null | wc -l | xargs echo "volumes:"

cat <<'EOF'

If the containers above look right, delete the old copies. On a big image store
this takes 10-30 minutes; -b runs it in the background:
  sudo -b rm -rf /var/lib/docker.old /var/lib/containerd.old
When `pgrep -x rm` prints nothing, start a new snapper baseline so old
snapshots stop holding Docker data (list with `sudo snapper -c root list`):
  sudo snapper -c root delete <old numbers>
  sudo snapper -c root create -d "baseline after docker split"
EOF
