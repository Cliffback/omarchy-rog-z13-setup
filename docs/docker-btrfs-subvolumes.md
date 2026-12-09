# Docker on its own btrfs subvolumes

Phase 28 (`scripts/btrfs-docker-subvolumes.sh`) moves `/var/lib/docker` and
`/var/lib/containerd` into top-level btrfs subvolumes `@docker` and
`@containerd`, mounted from `/etc/fstab`:

```
UUID=<root uuid>  /var/lib/docker      btrfs  <root options>,subvol=/@docker      0 0
UUID=<root uuid>  /var/lib/containerd  btrfs  <root options>,subvol=/@containerd  0 0
```

## Why

Snapper's `root` config snapshots `@`. Before the split, Docker's data lived
inside `@`, so every snapshot (pre/post pacman snapshots, the manual baseline)
kept a reference to every image layer and volume that existed when it was
taken. On 2026-12-09 removing 240 Docker volumes (~163 GB) freed nothing and
free space even dropped, because snapshots 30–32 still held the data. Separate
subvolumes are not part of `@` snapshots, the same way Omarchy already keeps
`@log` and `@pkg` out.

Docker uses the containerd image store here (`docker info` → `overlayfs`,
containerd snapshotter), so image layers are under `/var/lib/containerd`, and
volumes and container metadata under `/var/lib/docker`. Both have to move.

## What the script does

1. Refuses to start with under 30 GiB unallocated (see below).
2. Stops `docker.socket`, `docker.service`, `containerd.service`, and unmounts
   container rootfs overlays that stay mounted after the daemon stops.
3. Mounts the top level (`subvolid=5`) and, per directory, creates the
   subvolume and copies `@/var/lib/<name>` into it with
   `cp -a --reflink=always`. Copying between two paths on that one mount is
   required: across different mounts, or through an overlay mountpoint,
   reflink fails with `Invalid cross-device link`.
4. Renames the original to `<name>.old`, creates an empty mountpoint, appends
   the fstab line, mounts it.
5. Restarts containerd and Docker on any exit, also on failure, and lists the
   containers and the volume count.

It is idempotent: already-mounted directories are skipped, and a partial
subvolume from an interrupted run is deleted and redone.

## Afterwards

```bash
docker ps -a                                       # same containers as before
sudo -b rm -rf /var/lib/docker.old /var/lib/containerd.old
pgrep -x rm                                        # wait until this prints nothing
sudo snapper -c root list
sudo snapper -c root delete <old numbers>
sudo snapper -c root create -d "baseline after docker split"
```

Deleting the `.old` trees takes 10–30 minutes on a large image store (hundreds
of thousands of small pnpm files, each with shared extents to update), which
looks like a hang in the foreground. Create the new baseline only after it
finishes, or the snapshot pins whatever was still there.

Free space does not grow when the `.old` copies go: the subvolumes share the
same extents. The gain is that Docker cleanup frees space from then on.

## Metadata ENOSPC: "disk full" with free space

The first full run died with thousands of `No space left on device` while `df`
showed 86 GB free. `btrfs filesystem usage /` showed the real state:

```
Device unallocated:   1.00MiB
Metadata,DUP: Size:38.00GiB, Used:37.50GiB (98.67%)
```

All raw space was already allocated to data chunks, so metadata could not
grow, and every reflinked extent adds metadata (back references). Recovery:

```bash
sudo snapper -c root delete 30-32
sudo btrfs subvolume sync /          # wait for the cleaner
for u in 0 5 10 25 40; do sudo btrfs balance start -dusage=$u /; done
sudo btrfs filesystem usage /
```

That returned 57 GiB to unallocated and dropped metadata to 44%. Check
`btrfs filesystem usage /`, not `df`, whenever writes fail with free space
showing.

### containerd without plugins

containerd started while metadata was full comes up `active` but logs
`failed to load plugin ... no space left on device` for the bolt metadata,
snapshotter, leases and content plugins. dockerd then exits with
`error initializing buildkit: ... unknown service containerd.services.leases.v1.Leases`.
Once space is back, `sudo systemctl restart containerd` and start Docker again.

## Undo

Stop Docker, copy `@docker`/`@containerd` back into `/var/lib/<name>` on `@`
(reflink copy from a `subvolid=5` mount, as above), remove the two fstab
lines, `systemctl daemon-reload`, delete the subvolumes.
