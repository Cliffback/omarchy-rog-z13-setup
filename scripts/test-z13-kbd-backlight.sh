#!/bin/bash
# Tests for templates/z13-kbd-backlight.
#
# Every input is a fixture: a fake LED class tree, a state dir, a
# systemd-backlight dir and a /run/user tree. logger is a stub. No root, no
# real LED writes. Ownership of seeded lock files needs root; it is covered by
# the live checks in docs/hibernation.md.
#
# Run: scripts/test-z13-kbd-backlight.sh [path-to-helper]

set -u

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO=$(dirname -- "$HERE")
HELPER="${1:-$REPO/templates/z13-kbd-backlight}"

[[ -r $HELPER ]] || { echo "error: helper not found: $HELPER" >&2; exit 2; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/z13-kbd-test.XXXXXX") || exit 2
FAILED=0
LED=asus::kbd_backlight

cleanup() { rm -rf -- "$TMP"; }
trap cleanup EXIT

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; FAILED=1; }
check() { local d=$1; shift; if "$@"; then pass "$d"; else fail "$d"; fi; }

# Fresh sandbox. $1 = live brightness.
setup() {
    rm -rf -- "$TMP/leds" "$TMP/state" "$TMP/sysd" "$TMP/run"
    mkdir -p "$TMP/leds/$LED" "$TMP/state" "$TMP/sysd" "$TMP/run/1000"
    printf '%s\n' "${1:-2}" > "$TMP/leds/$LED/brightness"
    printf '3\n'            > "$TMP/leds/$LED/max_brightness"
    printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/log"\n' "$TMP" > "$TMP/logger"
    chmod +x "$TMP/logger"
    : > "$TMP/log"
}

run() {
    env Z13_KBD_LEDS_DIR="$TMP/leds" \
        Z13_KBD_STATE_DIR="$TMP/state" \
        Z13_KBD_SYSTEMD_DIR="$TMP/sysd" \
        Z13_KBD_RUN_USER_DIR="$TMP/run" \
        Z13_KBD_LOGGER="$TMP/logger" \
        "$HELPER" "$@"
}

state()   { cat "$TMP/state/$LED" 2>/dev/null; }
live()    { cat "$TMP/leds/$LED/brightness"; }
lockf()   { printf '%s' "$TMP/run/1000/omarchy-brightness-keyboard-$LED"; }
eq()      { [[ $1 == "$2" ]]; }
logged()  { grep -qF -- "$1" "$TMP/log"; }

# --- save -----------------------------------------------------------------

setup 2; run save
check "save: live 2 -> state 2"                 eq "$(state)" 2
check "save: logs (live)"                        logged "save: $LED=2 (live)"

setup 0; printf '1\n' > "$TMP/state/$LED"; run save
check "save: live 0, no lock file -> state kept" eq "$(state)" 1

setup 0; run save
check "save: live 0, no state -> nothing written" test ! -e "$TMP/state/$LED"

setup 0; printf '2\n' > "$(lockf)"; printf '1\n' > "$TMP/state/$LED"; run save
check "save: live 0 -> lock file value"          eq "$(state)" 2
check "save: logs (lock)"                        logged "save: $LED=2 (lock)"

setup 0; printf '0\n' > "$(lockf)"; printf '1\n' > "$TMP/state/$LED"; run save
check "save: lock file 0 -> state kept"          eq "$(state)" 1

setup 7; run save
check "save: clamps 7 -> 3"                      eq "$(state)" 3

# --- off ------------------------------------------------------------------

setup 2; printf '2\n' > "$TMP/state/$LED"; run off
check "off: LED 0"                               eq "$(live)" 0
check "off: state untouched"                     eq "$(state)" 2

# --- restore --------------------------------------------------------------

setup 0; printf '2\n' > "$TMP/state/$LED"; run restore
check "restore: state 2 -> LED 2"                eq "$(live)" 2
check "restore: logs now="                       logged "restore: $LED=2 now=2"

setup 0; run restore
check "restore: missing state -> max"            eq "$(live)" 3
check "restore: max persisted"                   eq "$(state)" 3
check "restore: logs default=max"                logged "(default=max)"

setup 0; printf '0\n' > "$TMP/state/$LED"; run restore
check "restore: state 0 -> max"                  eq "$(live)" 3

setup 0; printf 'junk\n' > "$TMP/state/$LED"; run restore
check "restore: non-numeric state -> max"        eq "$(live)" 3

setup 0; printf '9\n' > "$TMP/state/$LED"; run restore
check "restore: clamps 9 -> 3"                   eq "$(live)" 3

setup 0; printf '2\n' > "$TMP/state/$LED"; run restore
check "restore: no lock-file seed"               test ! -e "$(lockf)"
check "restore: no .lock file"                   test ! -e "$(lockf).lock"

# --- boot-restore ---------------------------------------------------------

sysf="$TMP/sysd/platform-asus-nb-wmi:leds:$LED"

setup 0; printf '1\n' > "$TMP/state/$LED"; touch -d '-1 hour' "$TMP/state/$LED"
printf '2\n' > "$sysf"; run boot-restore
check "boot: newer non-zero systemd adopted"     eq "$(live)" 2
check "boot: adoption persisted"                 eq "$(state)" 2
check "boot: log names the platform file"        logged "platform-asus-nb-wmi:leds:$LED"

setup 0; printf '1\n' > "$TMP/state/$LED"; touch -d '-1 hour' "$TMP/state/$LED"
printf '0\n' > "$sysf"; run boot-restore
check "boot: newer 0 ignored"                    eq "$(live)" 1

setup 0; printf '1\n' > "$TMP/state/$LED"
printf '3\n' > "$sysf"; touch -d '-1 hour' "$sysf"; run boot-restore
check "boot: older systemd ignored"              eq "$(live)" 1

setup 0; printf '2\n' > "$sysf"; run boot-restore
check "boot: no state, systemd 2 adopted"        eq "$(live)" 2

setup 0; printf '0\n' > "$sysf"; run boot-restore
check "boot: no state, systemd 0 -> max"         eq "$(live)" 3

setup 0
stale="$TMP/sysd/pci-0000:c6:00.0-usb-0:4:1.0:leds:$LED"
printf '1\n' > "$stale"; touch -d '-30 days' "$stale"
printf '2\n' > "$sysf"; touch -d '-1 day' "$sysf"
run boot-restore
check "boot: newest of two systemd files wins"   eq "$(live)" 2
setup 0
printf '1\n' > "$stale"
printf '2\n' > "$sysf"; touch -d '-1 day' "$sysf"
run boot-restore
check "boot: newest wins regardless of glob order" eq "$(live)" 1

setup 0; printf '2\n' > "$TMP/state/$LED"; run boot-restore
check "boot: no seed"                            test ! -e "$(lockf)"

# --- seed-lock ------------------------------------------------------------

setup 2; printf '2\n' > "$TMP/state/$LED"; run seed-lock
check "seed: absent -> written"                  eq "$(cat "$(lockf)" 2>/dev/null)" 2
check "seed: no .lock file"                      test ! -e "$(lockf).lock"
check "seed: no tmp left"                        eq "$(find "$TMP/run" -name '*.tmp*' | wc -l)" 0

setup 2; printf '2\n' > "$TMP/state/$LED"; printf '0\n' > "$(lockf)"; run seed-lock
check "seed: 0 -> written"                       eq "$(cat "$(lockf)")" 2

setup 2; printf '2\n' > "$TMP/state/$LED"; : > "$(lockf)"; run seed-lock
check "seed: empty -> written"                   eq "$(cat "$(lockf)")" 2

setup 2; printf '2\n' > "$TMP/state/$LED"; printf '1\n' > "$(lockf)"; run seed-lock
check "seed: non-zero left alone"                eq "$(cat "$(lockf)")" 1

setup 2; run seed-lock
check "seed: no state -> nothing"                test ! -e "$(lockf)"

# --- misc -----------------------------------------------------------------

setup 2; rm -rf "$TMP/leds/$LED"
check "no LED: save exits 0"                     run save
check "no LED: restore exits 0"                  run restore
check "bad subcommand exits 0"                   run bogus

echo
if ((FAILED)); then echo "Some tests FAILED"; exit 1; fi
echo "All tests passed"
