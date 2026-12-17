# Runs one storage sweep of ~/.pi/agent/bin for a launchd agent
# (modules/storage-sweeps.nix; owner decisions 2026-12-17, audit
# ~/.pi/artifacts/retro-2026-12-17/storage-trash.md sections 6 and 7):
#   trash-expire     removes ~/.Trash items that entered the Trash > N days ago
#   artifacts-sweep  task folders and .backup entries of ~/.pi/artifacts
#   tmp-sweep        old, unheld top-level entries of $TMPDIR and /private/tmp
# Each lists only, unless given --delete. The sweeps are scripts for the BSD
# tools of macOS (stat -f, date -r, du -P, lsof, ps), so they run with the
# system PATH only. The launchd log (STORAGE_SWEEP_LOG) and the sweep's
# removal log (~/.pi/artifacts/storage/<sweep>.log) are capped at 10 MB first,
# emptied in place (see log-size-cap.nix).
# Usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep> [args...]
{ writeShellApplication, callPackage }:

let
  cap = callPackage ./log-size-cap.nix { };
in
writeShellApplication {
  name = "storage-sweep";
  runtimeInputs = [ ];
  text = ''
    case "''${1:-}" in
      trash-expire | artifacts-sweep | tmp-sweep) ;;
      *)
        echo "usage: storage-sweep <trash-expire|artifacts-sweep|tmp-sweep> [args...]" >&2
        exit 64
        ;;
    esac
    name=$1
    shift
    max=$((10 * 1024 * 1024))
    if [ -n "''${STORAGE_SWEEP_LOG:-}" ]; then
      ${cap}/bin/log-size-cap "$max" "$STORAGE_SWEEP_LOG" || true
    fi
    ${cap}/bin/log-size-cap "$max" "$HOME/.pi/artifacts/storage/$name.log" || true
    echo "$(/bin/date +%Y-%m-%dT%H:%M:%S%z) storage-sweep: $name $*"
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    exec "$HOME/.pi/agent/bin/$name" "$@"
  '';
}
