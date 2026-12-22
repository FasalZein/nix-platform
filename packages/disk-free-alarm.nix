# Warns when the data volume runs low on space (owner decision 2026-12-18:
# limit "50 GB", channel "macOS notification"). Run every 600 s by the
# disk-free-alarm launchd agent of modules/storage-sweeps.nix.
# Reads the available column of df -kP for the volume (1024-byte blocks; the
# limit is in GiB as df counts them). Under the limit it posts one macOS
# notification through osascript (Notification Center, as storage-sweep does)
# when the volume first falls under, then again each hour while it stays
# under; above the limit it posts nothing. df failing or printing something
# unreadable is a warning too (also at most once an hour).
# Writes only ~/.pi/artifacts/storage/disk-free-alarm.log (one line per
# warning and one for the return above the limit) and its state file beside
# it, disk-free-alarm.state (below_since, last_warned, error_warned,
# clean_warned, orphans_cleaned; epoch seconds).
# With a build age (owner decision 2026-12-22) it also removes Rust build
# folders through kache, which knows every folder a build used, and logs how
# many went and the free space before and after:
#   under the limit, on every run: kache clean --stale <age> --yes (folders no
#     build used for that long, and folders whose workspace is gone);
#   above it, once a day: kache clean --orphans --yes (workspace gone only).
# kache spares builds in progress: before it removes a folder it takes that
# folder's lease (a rustc started through kache holds one), checks Cargo's own
# .cargo-lock files and looks for running programs from the folder (kache
# 2.5.1, src/cli.rs remove_targets). A host without kache: nothing is cleaned.
# df, the notifier, kache and the clock are build arguments, not environment
# variables, so the flake check can replace them and nothing in the user's
# environment can; the script reads only HOME.
# Usage: disk-free-alarm <limit-GiB> [build-age, as 1h or 2d]
{ writeShellApplication, coreutils, gawk
, notifier ? "/usr/bin/osascript"
, df ? "/bin/df"
, clock ? "${coreutils}/bin/date +%s"
, volume ? "/System/Volumes/Data"
# Not "kache": callPackage would fill that with the kache of nixpkgs. The
# script expands $HOME.
, kacheBin ? "$HOME/.cargo/bin/kache"
}:

writeShellApplication {
  name = "disk-free-alarm";
  runtimeInputs = [ coreutils gawk ];
  text = ''
    export LC_ALL=C
    limit_gib=''${1:-}
    case $limit_gib in
      "" | *[!0-9]* | 0)
        echo "usage: disk-free-alarm <limit-GiB> [build-age]" >&2
        exit 64
        ;;
    esac
    stale=''${2:-}
    if [ -n "$stale" ] && ! [[ $stale =~ ^[1-9][0-9]*[hd]$ ]]; then
      echo "disk-free-alarm: the build age must be like 1h or 2d" >&2
      exit 64
    fi
    kache="${kacheBin}"
    limit_kib=$((limit_gib * 1048576))
    vol="${volume}"
    dir=$HOME/.pi/artifacts/storage
    log=$dir/disk-free-alarm.log
    state=$dir/disk-free-alarm.state
    # shellcheck disable=SC2088 # shown in the notice, not expanded
    look="~/.pi/artifacts/storage/"
    now=$(${clock})
    case $now in
      "" | *[!0-9]*)
        echo "disk-free-alarm: the clock printed '$now'" >&2
        exit 70
        ;;
    esac
    stamp() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

    notify() {
      if [ -x "${notifier}" ]; then
        "${notifier}" -e 'on run argv' -e 'display notification (item 1 of argv) with title "disk-free-alarm"' -e 'end run' "$1" >/dev/null 2>&1 || true
      fi
    }
    logline() {
      mkdir -p "$dir"
      printf '%s disk-free-alarm: %s\n' "$(stamp "$now")" "$1" >> "$log"
    }

    below_since=""
    last_warned=""
    error_warned=""
    clean_warned=""
    orphans_cleaned=""
    old=""
    if [ -f "$state" ]; then
      old=$(cat "$state")
      while IFS='=' read -r key value; do
        case $value in "" | *[!0-9]*) continue ;; esac
        case $key in
          below_since) below_since=$value ;;
          last_warned) last_warned=$value ;;
          error_warned) error_warned=$value ;;
          clean_warned) clean_warned=$value ;;
          orphans_cleaned) orphans_cleaned=$value ;;
        esac
      done <<< "$old"
    fi
    # Due when never warned, an hour has passed, or the clock went back.
    due() { [ -z "$1" ] || [ "$now" -lt "$1" ] || [ $((now - $1)) -ge 3600 ]; }
    # Writes the state file only when it changes.
    save() {
      local new=""
      if [ -n "$below_since" ]; then new+="below_since=$below_since"$'\n'; fi
      if [ -n "$last_warned" ]; then new+="last_warned=$last_warned"$'\n'; fi
      if [ -n "$error_warned" ]; then new+="error_warned=$error_warned"$'\n'; fi
      if [ -n "$clean_warned" ]; then new+="clean_warned=$clean_warned"$'\n'; fi
      if [ -n "$orphans_cleaned" ]; then new+="orphans_cleaned=$orphans_cleaned"$'\n'; fi
      if [ "''${new%$'\n'}" != "$old" ]; then
        mkdir -p "$dir"
        printf '%s' "$new" > "$state"
      fi
    }

    # Sets out, rc and avail (KiB; empty when df gave no number).
    read_free() {
      rc=0
      out=$(${df} -kP "$vol" 2>&1) || rc=$?
      avail=""
      if [ "$rc" = 0 ]; then
        avail=$(printf '%s\n' "$out" | awk 'NR == 1 && $4 != "Available" { bad = 1 } NR == 2 { a = $4 } END { if (!bad && NR == 2 && a ~ /^[0-9]+$/) print a }')
      fi
    }
    gib() { awk -v k="$1" 'BEGIN { printf "%.1f", k / 1048576 }'; }
    # clean_builds <kache clean options>: logs what went; a failure once an hour.
    clean_builds() {
      local said crc=0 n
      # 20 minutes at most, so a hung kache cannot stop the alarm for good.
      said=$(timeout 1200 "$kache" clean "$@" --yes 2>&1 < /dev/null) || crc=$?
      n=$(printf '%s\n' "$said" | grep -c '^  removed ' || true)
      if [ "$n" -gt 0 ]; then
        read_free
        logline "kache clean $*: removed $n Rust build folders; $gb GB free before, $(gib "''${avail:-0}") GB after"
      fi
      if [ "$crc" = 0 ]; then
        clean_warned=""
      elif due "$clean_warned"; then
        logline "kache clean $* exited $crc: $(printf '%s\n' "$said" | tail -n 1 | cut -c1-200)"
        clean_warned=$now
      fi
    }

    read_free
    if [ -z "$avail" ]; then
      if [ "$rc" != 0 ]; then
        reason="df exited $rc: $(printf '%s\n' "$out" | tail -n 1 | cut -c1-200)"
      else
        reason="df printed no readable available column: $(printf '%s' "$out" | tr '\n' ' ' | cut -c1-200)"
      fi
      if due "$error_warned"; then
        notify "Could not read the free space of $vol ($reason). Log: $look""disk-free-alarm.log"
        logline "could not read the free space of $vol: $reason"
        error_warned=$now
      fi
      save
      exit 2
    fi
    error_warned=""
    gb=$(gib "$avail")
    if [ "$avail" -lt "$limit_kib" ]; then
      if [ -z "$below_since" ]; then
        below_since=$now
        last_warned=""
      fi
      if due "$last_warned"; then
        notify "Only $gb GB free on $vol (limit $limit_gib GB). Look in $look"
        logline "$gb GB free on $vol, under the limit of $limit_gib GB since $(stamp "$below_since")"
        last_warned=$now
      fi
      # Saved first: a clean can take minutes and may be killed.
      save
      if [ -n "$stale" ] && [ -x "$kache" ]; then
        clean_builds --stale "$stale"
      fi
    else
      if [ -n "$below_since" ]; then
        logline "$gb GB free on $vol, back above the limit of $limit_gib GB (under since $(stamp "$below_since"))"
        below_since=""
        last_warned=""
      fi
      if [ -n "$stale" ] && [ -x "$kache" ] && { [ -z "$orphans_cleaned" ] || [ "$now" -lt "$orphans_cleaned" ] || [ $((now - orphans_cleaned)) -ge 86400 ]; }; then
        orphans_cleaned=$now
        clean_builds --orphans
      fi
    fi
    if [ -f "$state" ]; then old=$(cat "$state"); fi
    save
  '';
}
