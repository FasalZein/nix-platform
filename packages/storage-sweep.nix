# Runs one storage sweep for a launchd agent (modules/storage-sweeps.nix) or
# for pi's daily runner (owner decisions 2026-12-17, 2026-12-18, 2026-12-22):
#   trash-expire     removes ~/.Trash items that entered the Trash > N days ago
#   artifacts-sweep  task folders and .backup entries of ~/.pi/artifacts
#   tmp-sweep        old, allowlisted, unheld leftovers in the user temp folder and /private/tmp
#   scratch-sweep    old, unheld session work folders in ~/.pi/scratch
#   artifacts-archive  old artifact task folders, copied to an external volume and
#                    replaced by their *.md files and a MOVED.txt
#   guard-saves-expire  the saves of shell-guard (git refs under refs/shell-guard/) > N days old
# Each lists only, unless given --delete (artifacts-archive: --move).
#
# What runs is the approved copy in ./storage-sweeps, built into the Nix store.
# The scripts are written and tested in ~/.pi/agent (bin, tests/storage-*.test.ts, tests/guard-saves-expire.test.ts),
# the one place to edit them. To approve a change: copy them here with
#   packages/storage-sweeps/approve
# commit, relock the host repository and rebuild (the owner's step). Until
# then an edit in ~/.pi/agent changes nothing and stops nothing. (From
# 2026-12-18 to 2026-12-22 the live files were compared with approved hashes:
# an edited comment stopped tmp-sweep for three nights.)
#
# The copy runs under /bin/bash with a cleared environment (HOME and the
# system PATH only: BSD stat, du, date, lsof, ps), so no SWEEP_* test variable
# reaches it. The launchd log (STORAGE_SWEEP_LOG) and the removal log
# (~/.pi/artifacts/storage/<sweep>.log) are capped at 10 MB first, emptied in
# place (see log-size-cap.nix).
# A run that ends non-zero (a bad keep line, no Full Disk Access, a failed log
# write) posts a macOS notification through osascript, with the last error
# line and the log path. STORAGE_SWEEP_STATUS names a file that gets
# "<day> started" and then "<day> <exit code> [last error line]"; the next pi
# session shows a failure from it (~/.pi/agent/extensions/lib/storage-daily.ts),
# since a banner at 04:00 is not seen.
# Usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep|scratch-sweep|artifacts-archive|guard-saves-expire> [args...]
{ writeShellApplication, callPackage, coreutils, sweeps ? ./storage-sweeps, notifier ? "/usr/bin/osascript" }:

let
  cap = callPackage ./log-size-cap.nix { };
in
writeShellApplication {
  name = "storage-sweep";
  runtimeInputs = [ coreutils ];
  text = ''
    case "''${1:-}" in
      trash-expire | artifacts-sweep | tmp-sweep | scratch-sweep | artifacts-archive | guard-saves-expire) ;;
      *)
        echo "usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep|scratch-sweep|artifacts-archive|guard-saves-expire> [args...]" >&2
        exit 64
        ;;
    esac
    name=$1
    shift
    day=$(date +%Y-%m-%d)
    # Best effort: a status that cannot be written never stops the sweep.
    status() {
      local f=''${STORAGE_SWEEP_STATUS:-}
      if [ -n "$f" ]; then
        { mkdir -p "$(dirname "$f")" && printf '%s\n' "$day $1" > "$f.tmp" && mv -f "$f.tmp" "$f"; } || true
      fi
    }
    status started
    max=$((10 * 1024 * 1024))
    if [ -n "''${STORAGE_SWEEP_LOG:-}" ]; then
      ${cap}/bin/log-size-cap "$max" "$STORAGE_SWEEP_LOG" || true
    fi
    ${cap}/bin/log-size-cap "$max" "$HOME/.pi/artifacts/storage/$name.log" || true
    echo "$(date +%Y-%m-%dT%H:%M:%S%z) storage-sweep: $name $*"
    err=$(mktemp "''${TMPDIR:-/tmp}/storage-sweep.XXXXXX")
    trap 'rm -f "$err"' EXIT
    rc=0
    env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/bash "${sweeps}/$name" "$@" 2> "$err" || rc=$?
    cat "$err" >&2
    if [ "$rc" = 0 ]; then
      status 0
    else
      why=$(tail -n 1 "$err")
      status "$rc''${why:+ $why}"
      if [ -x "${notifier}" ]; then
        "${notifier}" -e 'on run argv' -e 'display notification (item 1 of argv) with title "storage-sweep"' -e 'end run' "$name exited $rc: $why (log: ''${STORAGE_SWEEP_LOG:-launchd log})" >/dev/null 2>&1 || true
      fi
    fi
    exit "$rc"
  '';
}
