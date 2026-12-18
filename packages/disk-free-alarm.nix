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
# it, disk-free-alarm.state (below_since, last_warned, error_warned; epoch
# seconds; empty while above). It deletes nothing.
# df, the notifier and the clock are build arguments, not environment
# variables, so the flake check can replace them and nothing in the user's
# environment can; the script reads only HOME.
# Usage: disk-free-alarm <limit-GiB>
{ writeShellApplication, coreutils, gawk
, notifier ? "/usr/bin/osascript"
, df ? "/bin/df"
, clock ? "${coreutils}/bin/date +%s"
, volume ? "/System/Volumes/Data"
}:

writeShellApplication {
  name = "disk-free-alarm";
  runtimeInputs = [ coreutils gawk ];
  text = ''
    export LC_ALL=C
    limit_gib=''${1:-}
    case $limit_gib in
      "" | *[!0-9]* | 0)
        echo "usage: disk-free-alarm <limit-GiB>" >&2
        exit 64
        ;;
    esac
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
    old=""
    if [ -f "$state" ]; then
      old=$(cat "$state")
      while IFS='=' read -r key value; do
        case $value in "" | *[!0-9]*) continue ;; esac
        case $key in
          below_since) below_since=$value ;;
          last_warned) last_warned=$value ;;
          error_warned) error_warned=$value ;;
        esac
      done <<< "$old"
    fi
    # Due when never warned, an hour has passed, or the clock went back.
    due() { [ -z "$1" ] || [ "$now" -lt "$1" ] || [ $((now - $1)) -ge 3600 ]; }
    # Writes the state file only when it changes; empty while above the limit.
    save() {
      local new=""
      if [ -n "$below_since" ]; then new+="below_since=$below_since"$'\n'; fi
      if [ -n "$last_warned" ]; then new+="last_warned=$last_warned"$'\n'; fi
      if [ -n "$error_warned" ]; then new+="error_warned=$error_warned"$'\n'; fi
      if [ "''${new%$'\n'}" != "$old" ]; then
        mkdir -p "$dir"
        printf '%s' "$new" > "$state"
      fi
    }

    rc=0
    out=$(${df} -kP "$vol" 2>&1) || rc=$?
    avail=""
    if [ "$rc" = 0 ]; then
      avail=$(printf '%s\n' "$out" | awk 'NR == 1 && $4 != "Available" { bad = 1 } NR == 2 { a = $4 } END { if (!bad && NR == 2 && a ~ /^[0-9]+$/) print a }')
    fi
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
    gb=$(awk -v k="$avail" 'BEGIN { printf "%.1f", k / 1048576 }')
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
    elif [ -n "$below_since" ]; then
      logline "$gb GB free on $vol, back above the limit of $limit_gib GB (under since $(stamp "$below_since"))"
      below_since=""
      last_warned=""
    fi
    save
  '';
}
