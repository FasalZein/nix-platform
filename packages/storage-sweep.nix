# Runs one storage sweep of ~/.pi/agent/bin for a launchd agent
# (modules/storage-sweeps.nix; owner decisions 2026-12-17, audit
# ~/.pi/artifacts/retro-2026-12-17/storage-trash.md sections 6 and 7):
#   trash-expire     removes ~/.Trash items that entered the Trash > N days ago
#   artifacts-sweep  task folders and .backup entries of ~/.pi/artifacts
#   tmp-sweep        old, allowlisted, unheld leftovers in the user temp folder and /private/tmp
#   scratch-sweep    old, unheld session work folders in ~/.pi/scratch (2026-12-18)
#   artifacts-archive  old artifact task folders, copied to an external volume and
#                    replaced by their *.md files and a MOVED.txt (2026-12-18)
# Each lists only, unless given --delete (artifacts-archive: --move).
# Pinned: the wrapper copies the sweep and lib/sweep.sh into a private folder,
# checks each copy's sha256 against storage-sweep-hashes.nix and runs the copy
# only when both match (exit 3 otherwise). So a later commit in ~/.pi/agent
# changes nothing at 04:00 until the owner updates the hashes and rebuilds.
# The copy runs under /bin/bash with a cleared environment (HOME and the
# system PATH only: BSD stat, du, date, lsof, ps), so no SWEEP_* test variable
# reaches it. The launchd log (STORAGE_SWEEP_LOG) and the removal log
# (~/.pi/artifacts/storage/<sweep>.log) are capped at 10 MB first, emptied in
# place (see log-size-cap.nix).
# A run that ends non-zero (a bad keep line, no Full Disk Access, a pin
# mismatch, a failed log write) also posts a macOS notification through
# osascript (Notification Center, part of macOS; no new service), with the
# last error line and the log path.
# Usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep|scratch-sweep|artifacts-archive> [args...]
{ writeShellApplication, callPackage, coreutils, storageSweepHashes ? import ./storage-sweep-hashes.nix, notifier ? "/usr/bin/osascript" }:

let
  cap = callPackage ./log-size-cap.nix { };
in
writeShellApplication {
  name = "storage-sweep";
  runtimeInputs = [ coreutils ];
  text = ''
    case "''${1:-}" in
      trash-expire) want=${storageSweepHashes."trash-expire"} ;;
      artifacts-sweep) want=${storageSweepHashes."artifacts-sweep"} ;;
      tmp-sweep) want=${storageSweepHashes."tmp-sweep"} ;;
      scratch-sweep) want=${storageSweepHashes."scratch-sweep"} ;;
      artifacts-archive) want=${storageSweepHashes."artifacts-archive"} ;;
      *)
        echo "usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep|scratch-sweep|artifacts-archive> [args...]" >&2
        exit 64
        ;;
    esac
    want_lib=${storageSweepHashes."lib/sweep.sh"}
    name=$1
    shift
    max=$((10 * 1024 * 1024))
    if [ -n "''${STORAGE_SWEEP_LOG:-}" ]; then
      ${cap}/bin/log-size-cap "$max" "$STORAGE_SWEEP_LOG" || true
    fi
    ${cap}/bin/log-size-cap "$max" "$HOME/.pi/artifacts/storage/$name.log" || true
    echo "$(date +%Y-%m-%dT%H:%M:%S%z) storage-sweep: $name $*"
    src=$HOME/.pi/agent/bin
    work=$(mktemp -d "''${TMPDIR:-/tmp}/storage-sweep.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    mkdir "$work/lib"
    cp "$src/$name" "$work/$name"
    cp "$src/lib/sweep.sh" "$work/lib/sweep.sh"
    notify() {
      local msg="$name exited $1: $2 (log: ''${STORAGE_SWEEP_LOG:-launchd log})"
      if [ -x "${notifier}" ]; then
        "${notifier}" -e 'on run argv' -e 'display notification (item 1 of argv) with title "storage-sweep"' -e 'end run' "$msg" >/dev/null 2>&1 || true
      fi
    }
    pin() {
      local got
      got=$(sha256sum "$1" | cut -d' ' -f1)
      if [ "$got" != "$2" ]; then
        echo "storage-sweep: $3 has sha256 $got, the approved one is $2 (storage-sweep-hashes.nix); not run" >&2
        notify 3 "not run: $3 differs from the approved copy"
        exit 3
      fi
    }
    pin "$work/$name" "$want" "$src/$name"
    pin "$work/lib/sweep.sh" "$want_lib" "$src/lib/sweep.sh"
    rc=0
    env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/bash "$work/$name" "$@" 2> "$work/err" || rc=$?
    cat "$work/err" >&2
    if [ "$rc" != 0 ]; then
      notify "$rc" "$(tail -n 1 "$work/err")"
    fi
    exit "$rc"
  '';
}
