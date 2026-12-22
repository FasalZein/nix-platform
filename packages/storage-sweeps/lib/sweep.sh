# shellcheck shell=bash
# Shared checks of the storage sweeps: bin/trash-expire, bin/tmp-sweep,
# bin/scratch-sweep, bin/artifacts-sweep and bin/artifacts-archive (owner
# decisions 2026-12-17 and 2026-12-18; audit
# ~/.pi/artifacts/retro-2026-12-17/storage-trash.md sections 4, 6 and 7;
# review ~/.pi/artifacts/retro-2026-12-17/review-storage-sweeps.md).
#
# These scripts run from launchd, outside pi, so shell-guard does not see them.
# They delete with /bin/rm -rf, and every removal passes sweep_remove:
#   - the root is judged by its resolved path, not its text (sweep_root): it
#     may not be a symlink, "/", the home folder or a folder above it, and
#     outside test mode it must be one of the roots the script is for;
#   - candidates come from find -P under the resolved root (no symlink is
#     followed, so find never leaves the root);
#   - the entry's parent, resolved with cd -P, must be the root (depth 1) or a
#     non-symlink direct child of it (depth 2);
#   - the caller checks the age again just before the delete;
#   - an entry that holds a mount point (a disk image, a share mounted inside
#     it) is never removed (sweep_mount_inside; logged refused-mount), and the
#     age rule and the permission repair stay on the entry's volume (find -x);
#   - before the rm, every folder inside the entry (the entry included) that
#     lacks the owner's write or search permission while find can still read
#     it gets u+rwx (sweep_open_up: find -x -P, -execdir chmod -h; no symlink
#     followed, nothing outside the entry touched), so a read-only subfolder
#     (a Go module cache, mode 555; a find-swap leftover, mode 644) does not
#     make the rm fail. A subfolder find cannot read (no read or no search
#     permission above it) makes the entry count as new: never selected;
#   - rm -rf -- <entry> gets no trailing slash: on a symlink rm removes the
#     link, and inside a folder rm walks physically (no symlink followed);
#   - no log line, no delete: a "removing" line is written before the rm and a
#     result line after it; a failed write stops the run (exit 3).
# One run per script at a time: a lock folder in the log folder (sweep_lock).
#
# Test mode: SWEEP_TEST=1. Only then do the options --root, --keep and
# --paths0 and the variables SWEEP_NOW (epoch seconds standing for now),
# SWEEP_LOG_DIR (replaces ~/.pi/artifacts/storage) and the tmp-sweep hooks
# work. The launchd wrapper runs the scripts with a cleared environment.
# Also here, used by more than one sweep: the process snapshot (lsof and ps,
# sweep_snapshot, sweep_heldnames, sweep_held) and the keep list and task
# folder selection of ~/.pi/artifacts (sweep_keep_load, sweep_kept,
# sweep_tasks_select), so artifacts-sweep and artifacts-archive select by one
# rule.
CDPATH=
# A pipeline fails when any of its steps fails (the rule of sweep_unknown).
set -o pipefail
# shellcheck source=lsof-names.sh
. "${BASH_SOURCE[0]%/*}/lsof-names.sh"
if [ -z "${HOME:-}" ] || [ "${HOME#/}" = "${HOME:-}" ]; then
  echo "$SWEEP_NAME: HOME must be set to an absolute path" >&2; exit 2
fi
if [ "${SWEEP_TEST:-}" = 1 ]; then
  SWEEP_TEST=1
  SWEEP_NOW=${SWEEP_NOW:-$(date +%s)}
  SWEEP_LOG_DIR=${SWEEP_LOG_DIR:-$HOME/.pi/artifacts/storage}
else
  SWEEP_TEST=0
  SWEEP_NOW=$(date +%s)
  SWEEP_LOG_DIR=$HOME/.pi/artifacts/storage
fi
if [ "$SWEEP_TEST" = 1 ]; then
  SWEEP_LSOF_CMD=${SWEEP_LSOF:-lsof}; SWEEP_LSOF_TIMEOUT=${SWEEP_LSOF_TIMEOUT:-60}; SWEEP_LSOF_PAUSE=0
else
  SWEEP_LSOF_CMD=lsof; SWEEP_LSOF_TIMEOUT=60; SWEEP_LSOF_PAUSE=10
fi
SWEEP_CLEAN=()
SWEEP_LOCKED=
SWEEP_ASIDE_ROOT=
sweep_cleanup() {
  local p
  # First: a stopped run (a signal, a full log) puts back what it set aside.
  [ -n "$SWEEP_ASIDE_ROOT" ] && sweep_restore_all "$SWEEP_ASIDE_ROOT"
  for p in "${SWEEP_CLEAN[@]+"${SWEEP_CLEAN[@]}"}"; do /bin/rm -rf -- "$p"; done
  # By this run's pid: sweep_ref runs in a command substitution, a subshell,
  # so it cannot add its file to SWEEP_CLEAN (that leaked one file per run).
  /bin/rm -f -- "${TMPDIR:-/tmp}/sweep-ref.$$."*
  [ -n "$SWEEP_LOCKED" ] && /bin/rm -rf -- "$SWEEP_LOCKED"
  return 0
}
trap sweep_cleanup EXIT

# sweep_test_opt <option>: exits 64 unless test mode is on.
sweep_test_opt() {
  [ "$SWEEP_TEST" = 1 ] && return 0
  echo "$SWEEP_NAME: $1 works only in test mode (SWEEP_TEST=1)" >&2; exit 64
}

# sweep_days <value>: exits 64 unless a whole number.
sweep_days() {
  case "$1" in ''|*[!0-9]*) echo "$SWEEP_NAME: day limits must be whole numbers" >&2; exit 64;; esac
}

# sweep_iso <epoch>: UTC date for the list and the log.
sweep_iso() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }

# sweep_resolve <dir>: prints the physical path of <dir>; keeps a trailing
# newline of the name (command substitution would strip it).
sweep_resolve() {
  local p
  p=$(cd -P -- "$1" 2>/dev/null && pwd -P && echo x) || return 1
  p=${p%$'\n'x}
  # pwd -P prints // for a path through a symlink to / (seen with bash 3.2).
  while case "$p" in *//*) true;; *) false;; esac; do p=${p//\/\//\/}; done
  printf '%s' "$p"
}

# sweep_root <dir> [allowed-root...]: prints the resolved root, or refuses
# (status 1, a message on stderr): a symlink, no directory, a resolved "/",
# the resolved home folder or a folder above it, and outside test mode any
# root whose resolved path is not one of the resolved allowed roots.
sweep_root() {
  local r=$1 rr home a ra
  shift
  while [ "${#r}" -gt 1 ] && [ "${r%/}" != "$r" ]; do r=${r%/}; done
  if [ -L "$r" ]; then echo "$SWEEP_NAME: refused root $r: it is a symlink" >&2; return 1; fi
  if [ ! -d "$r" ]; then echo "$SWEEP_NAME: refused root $r: not a directory" >&2; return 1; fi
  rr=$(sweep_resolve "$r") || { echo "$SWEEP_NAME: refused root $r: cannot resolve it" >&2; return 1; }
  home=$(sweep_resolve "$HOME") || home=$HOME
  # By identity (device and inode, test -ef) as well as by text.
  if [ "$rr" = / ] || [ -z "$rr" ] || [ "$rr" -ef / ]; then
    echo "$SWEEP_NAME: refused root $r: it resolves to /" >&2; return 1
  fi
  a=$home
  while :; do
    if [ "$rr" -ef "$a" ] || [ "$rr" = "$a" ]; then
      echo "$SWEEP_NAME: refused root $r: it resolves to the home folder or above it ($rr)" >&2; return 1
    fi
    case "$a" in /|'') break;; esac
    a=${a%/*}; [ -n "$a" ] || a=/
  done
  case "$home/" in "$rr"/*) echo "$SWEEP_NAME: refused root $r: it resolves to the home folder or above it ($rr)" >&2; return 1;; esac
  if [ "$SWEEP_TEST" = 1 ]; then
    # Test mode: only a folder strictly inside a temp folder.
    for a in "$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null)" /private/tmp; do
      ra=$(sweep_resolve "$a") || continue
      case "$rr" in "$ra"/?*) printf '%s' "$rr"; return 0;; esac
    done
    echo "$SWEEP_NAME: refused root $r: test mode takes only a folder inside a temp folder" >&2; return 1
  else
    for a in "$@"; do
      ra=$(sweep_resolve "$a") || continue
      [ "$ra" = "$rr" ] && { printf '%s' "$rr"; return 0; }
    done
    echo "$SWEEP_NAME: refused root $r: not a root this script is for" >&2; return 1
  fi
}

# sweep_lock: one run per script. A stale lock (its pid gone) is taken over.
sweep_lock() {
  local l=$SWEEP_LOG_DIR/$SWEEP_NAME.lock pid s
  mkdir -p "$SWEEP_LOG_DIR" 2>/dev/null
  if ! mkdir "$l" 2>/dev/null; then
    pid=$(cat "$l/pid" 2>/dev/null)
    case "$pid" in ''|*[!0-9]*) pid=;; esac
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      echo "$SWEEP_NAME: another run (pid $pid) holds $l" >&2; exit 75
    fi
    if [ -z "$pid" ] && [ -n "$(find "$l" -maxdepth 0 -mmin -1 2>/dev/null)" ]; then
      echo "$SWEEP_NAME: $l is being taken" >&2; exit 75
    fi
    # Take the stale lock over by an atomic rename to a private name; only one
    # run can win it. When the renamed lock is not the one judged stale (another
    # run took it meanwhile), put it back and stop.
    s=$l.stale.$$
    mv "$l" "$s" 2>/dev/null || { echo "$SWEEP_NAME: $l was taken over by another run" >&2; exit 75; }
    if [ "$(cat "$s/pid" 2>/dev/null)" != "$pid" ]; then
      mv "$s" "$l" 2>/dev/null
      echo "$SWEEP_NAME: $l changed while being taken over" >&2; exit 75
    fi
    /bin/rm -rf -- "$s"
    mkdir "$l" 2>/dev/null || { echo "$SWEEP_NAME: cannot take $l" >&2; exit 75; }
  fi
  SWEEP_LOCKED=$l
  echo "$$" > "$l/pid" || { echo "$SWEEP_NAME: cannot write $l/pid" >&2; exit 3; }
}

# sweep_ref <epoch>: makes a file whose mtime is <epoch> (find -newer compares
# with it), and prints its path; sweep_cleanup finds it by the pid in its name.
sweep_ref() {
  local f
  f=$(mktemp "${TMPDIR:-/tmp}/sweep-ref.$$.XXXXXX") || return 1
  touch -t "$(date -r "$1" +%Y%m%d%H%M.%S)" "$f" || return 1
  printf '%s\n' "$f"
}

# sweep_old <path> <ref>: the one age rule of the temp and artifacts sweeps:
# nothing in the entry, the entry included, has a ctime (lstat, nanoseconds)
# later than <ref>'s mtime (the cutoff). ctime is never earlier than mtime and
# no tool can set it back, so this also catches content moved or copied in
# with old mtimes (mv, cp -p, cp -Rp, rsync -a, tar -x into an old subfolder).
# An error of find (an unreadable folder) counts as new: the entry is kept.
sweep_old() {
  local out
  out=$(find -x -P "$1" -newercm "$2" -print -quit 2>/dev/null) || return 1
  [ -z "$out" ]
}

# sweep_kib <path>: disk use in KiB (du -P: links are not followed).
sweep_kib() {
  local k
  k=$(du -skP -- "$1" 2>/dev/null | head -1 | cut -f1)
  case "$k" in ''|*[!0-9]*) k=0;; esac
  printf '%s\n' "$k"
}

# sweep_inside <root> <depth> <entry>: true when <entry> is a direct child
# (depth 1) or grandchild (depth 2) of the resolved <root>, with its parent
# resolved physically. The entry itself may be a symlink (rm removes the link).
sweep_inside() {
  local root=$1 depth=$2 e=$3 name parent rp rest
  case "$e" in "$root"/*) ;; *) return 1;; esac
  name=${e##*/}; parent=${e%/*}
  case "$name" in ''|.|..) return 1;; esac
  [ -e "$e" ] || [ -L "$e" ] || return 1
  rp=$(sweep_resolve "$parent") || return 1
  if [ "$depth" = 1 ]; then
    [ "$rp" = "$root" ]
  else
    case "$rp" in "$root"/*) ;; *) return 1;; esac
    rest=${rp#"$root"/}
    case "$rest" in ''|*/*) return 1;; esac
    [ ! -L "$parent" ]
  fi
}

# sweep_log <result> <kib> <entry-epoch> <path>: one line in the log; fails
# when the line cannot be written.
sweep_log() {
  mkdir -p "$SWEEP_LOG_DIR" 2>/dev/null
  printf '%s\t%s\t%sK\t%s\t%q\n' "$(sweep_iso "$(date +%s)")" "$1" "$2" "$(sweep_iso "$3")" "$4" 2>/dev/null >> "$SWEEP_LOG_DIR/$SWEEP_NAME.log"
}

# sweep_log_ready: before a delete run, the log must take a line.
sweep_log_ready() {
  mkdir -p "$SWEEP_LOG_DIR" 2>/dev/null
  if ! printf '%s\tstart\t%s\n' "$(sweep_iso "$(date +%s)")" "$SWEEP_NAME" 2>/dev/null >> "$SWEEP_LOG_DIR/$SWEEP_NAME.log"; then
    echo "$SWEEP_NAME: cannot write $SWEEP_LOG_DIR/$SWEEP_NAME.log; nothing removed" >&2; exit 3
  fi
}

# sweep_remove <root> <depth> <entry> <entry-epoch> <kib> [logged-path]: the
# one delete. The log names logged-path (an entry set aside is logged by its
# own name). Status 0 removed, 1 refused or failed, 3 the log failed (the
# caller stops).
sweep_remove() {
  local root=$1 depth=$2 e=$3 when=$4 kib=$5 shown=${6:-$3}
  if ! sweep_inside "$root" "$depth" "$e"; then
    sweep_log refused-outside-root "$kib" "$when" "$shown" || return 3
    return 1
  fi
  if sweep_mount_inside "$e" && [ "$SWEEP_BLIND" = 0 ]; then
    sweep_log refused-mount "$kib" "$when" "$shown" || return 3
    return 1
  fi
  if [ "$SWEEP_BLIND" = 1 ]; then
    sweep_log refused-unknown "$kib" "$when" "$shown" || return 3
    return 1
  fi
  sweep_log removing "$kib" "$when" "$shown" || return 3
  [ -d "$e" ] && [ ! -L "$e" ] && sweep_open_up "$e"
  if /bin/rm -rf -- "$e" 2>/dev/null && [ ! -e "$e" ] && [ ! -L "$e" ]; then
    sweep_log removed "$kib" "$when" "$shown" || return 3
    return 0
  fi
  sweep_log failed "$kib" "$when" "$shown" || return 3
  return 1
}

# sweep_fatal_log: stop after a failed log write.
sweep_fatal_log() {
  echo "$SWEEP_NAME: cannot write $SWEEP_LOG_DIR/$SWEEP_NAME.log; stopped" >&2; exit 3
}

# sweep_open_up <folder>: gives the owner read, write and search permission on
# every folder inside <folder>, <folder> included, that lacks one of them.
# find -P follows no symlink, -x stays on the volume of <folder>, and -type d
# matches only real folders, so nothing outside <folder> is reached;
# -execdir runs chmod from the parent folder on ./<name>, so no path
# component a same-user process swapped for a link meanwhile is followed, and
# chmod -h changes a symlink itself, never its target. -execdir ... \; runs
# before find reads the folder, so find then descends into it. Only for the
# delete: the chmod sets the ctime of the folders it changes.
sweep_open_up() {
  find -x -P "$1" -type d ! -perm -u=rwx -execdir /bin/chmod -h u+rwx {} \; 2>/dev/null
  return 0
}

# sweep_mount_inside <path>: true when a volume is mounted at <path> or below
# it (the mount table, in both the plain and the /System/Volumes/Data form of
# the path), or when the mount table cannot be read (fail closed). The path
# reaches awk through the environment (awk -v would read backslashes as
# escapes). A mount whose device field holds a blank (autofs "map ...") is
# not parsed; none lies under the sweeps' roots.
sweep_mount_inside() {
  local m p=$1 rc
  m=$(/sbin/mount 2>/dev/null) && [ -n "$m" ] || { sweep_unknown "the mount table"; return 0; }
  # 7, not 1, for "none": an awk that fails must not read as that answer.
  printf '%s\n' "$m" | sed -n 's/^[^ ]* on \(.*\) ([^()]*)$/\1/p' | A=$p B=/System/Volumes/Data$p awk '
    BEGIN { a = ENVIRON["A"]; b = ENVIRON["B"] }
    $0 == "/" { whole = 1 }
    $0 == a || $0 == b || index($0, a "/") == 1 || index($0, b "/") == 1 { found = 1 }
    END { exit found ? 0 : whole ? 7 : 8 }'
  rc=$?
  [ "$rc" = 7 ] && return 1
  [ "$rc" = 0 ] || sweep_unknown "the mount table"
  return 0
}

# ---------- a helper that fails means "I do not know"
# The one rule for lsof, ps, awk, grep, perl and the rest: only a whole answer
# may lead to a delete. A helper that fails, or whose output is cut short, goes
# to sweep_unknown. From then on sweep_held says "held" for every entry and
# sweep_look takes no new snapshot, so the run deletes nothing more, and it ends
# with exit 4. How a cut shows although the helper exits 0: every list ends with
# the line $SWEEP_WHOLE, and the lsof and ps lists must name every process that
# ran before and after them.
SWEEP_KNOWN=0 # 1: the snapshot in $SWEEP_WORK is whole
SWEEP_BLIND=0 # 1: a helper failed in this run
SWEEP_WHOLE=$'\002'
sweep_unknown() {
  [ "$SWEEP_BLIND" = 1 ] || echo "$SWEEP_NAME: cannot tell what is in use ($1 failed or was cut short); nothing more is deleted in this run" >&2
  SWEEP_KNOWN=0; SWEEP_BLIND=1
}
sweep_whole() { [ "$(tail -n 1 -- "$1" 2>/dev/null)" = "$SWEEP_WHOLE" ]; }
# sweep_finds <grep arguments>: found, or grep could not tell.
sweep_finds() {
  grep "$@" 2>/dev/null
  case $? in 0) return 0;; 1) return 1;; *) sweep_unknown grep; return 0;; esac
}

# ---------- the process snapshot (tmp-sweep, scratch-sweep, artifacts-archive)
# One lsof snapshot (open files, cwd, mapped files, unix sockets by their bind
# path, open files already unlinked) and one ps snapshot of command lines, in
# the folder $SWEEP_WORK; /tmp, /var and /etc paths in their /private form.
# lsof runs under a timeout (SWEEP_LSOF_TIMEOUT, 60 s). A snapshot that is not
# whole is tried twice more; then sweep_snapshot returns 1 (sweep_unknown).
SWEEP_WORK=
# Through a pipe to cat: lsof exits 0 when the disk is full and its list is cut
# short, cat does not. The timeout ends both: a child of lsof may hold the pipe.
sweep_run_lsof() {
  local lp cp wp rc crc
  /bin/rm -f -- "$SWEEP_WORK/pipe"
  mkfifo "$SWEEP_WORK/pipe" || return 1
  LC_ALL=C "$SWEEP_LSOF_CMD" -n -P -w -Fn > "$SWEEP_WORK/pipe" 2>/dev/null &
  lp=$!
  cat < "$SWEEP_WORK/pipe" > "$1" 2>/dev/null &
  cp=$!
  ( sleep "$SWEEP_LSOF_TIMEOUT" & s=$!; trap 'kill "$s" 2>/dev/null; exit 0' TERM; wait "$s"; kill -9 "$lp" "$cp" 2>/dev/null ) &
  wp=$!
  wait "$lp"; rc=$?
  wait "$cp"; crc=$?
  kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
  [ "$rc" = 0 ] && [ "$crc" = 0 ]
}
# The user's own processes: pid, state, effective user.
sweep_pids() { ps -x -o pid=,stat=,uid= > "$1" 2>/dev/null; }
# sweep_take: one try of the snapshot. The PI_SCRATCH value of each process that
# shows its environment joins the command lines: a job a pi session started
# holds that session's work folder. Only that variable is kept (an environment
# holds secrets). The awk step writes the names as paths and checks that no list
# is cut: every process of $SWEEP_WORK/before that still runs in after must be in
# all three. Left out: a process that is ending (Z, E) and one that runs as
# another user (ps itself, sudo), which lsof does not show without root.
sweep_take() {
  local w=$SWEEP_WORK LC_ALL=C
  # Exported in this function only: ps and awk read it.
  export LC_ALL
  sweep_pids "$w/before" && sweep_run_lsof "$w/lsof" &&
    ps -axww -o pid=,command= > "$w/ps" 2>/dev/null &&
    ps -axwwE -o pid=,command= 2>/dev/null | /usr/bin/perl -ne 'next unless /^\s*(\d+)/; my $pid = $1; print join(" ", $pid, /PI_SCRATCH=[^ ]+/g), "\n" or exit 1' > "$w/env" &&
    sweep_pids "$w/after" && lsof_names < "$w/lsof" > "$w/names" &&
    ME=$$ U=$(id -u) END_LINE=$SWEEP_WHOLE awk '
      FNR == 1 { file++ }
      file <= 2 && ($2 ~ /[ZE]/ || $3 != ENVIRON["U"]) { next }
      file == 1 { before[$1]; next }
      file == 2 { if ($1 in before) need[$1]; next }
      file == 3 && /^p/ { lsof[substr($0, 2)]; next }
      file == 3 && /^n/ { p = substr($0, 2)
        if (p ~ /^\/(tmp|var|etc)\// || p == "/tmp") p = "/private" p
        print p; next }
      file == 4 { ps[$1]; next }
      file == 5 { env[$1]; next }
      END { if (!(ENVIRON["ME"] in need)) exit 1
        for (p in need) if (!(p in lsof) || !(p in ps) || !(p in env)) exit 1
        print ENVIRON["END_LINE"] }' "$w/before" "$w/after" "$w/names" "$w/ps" "$w/env" | cat > "$w/paths" &&
    sweep_whole "$w/paths" && cat "$w/env" >> "$w/ps"
}
# sweep_snapshot: a fresh snapshot into $SWEEP_WORK/paths and $SWEEP_WORK/ps.
sweep_snapshot() {
  local try=1
  SWEEP_KNOWN=0
  until sweep_take; do
    if [ "$try" = 3 ]; then
      echo "$SWEEP_NAME: the process snapshot failed 3 times (lsof timeout or error)" >&2
      sweep_unknown "the process snapshot"; return 1
    fi
    try=$((try + 1)); sleep "$SWEEP_LSOF_PAUSE"
  done
  SWEEP_KNOWN=1
}
# sweep_heldnames <resolved-folder>: the names in it that an lsof path lies in;
# the line 001 when a path that may lie in it has an unreadable name.
sweep_heldnames() {
  A=$1/ END_LINE=$SWEEP_WHOLE awk 'BEGIN { a = ENVIRON["A"] }
    (i = index($0, "\001")) { p = substr($0, 1, i - 1); if (index(a, p) == 1 || (index(p, a) == 1 && substr(p, length(a) + 1) !~ /\//)) { print "\001"; next } }
    index($0, a) == 1 { s = substr($0, length(a) + 1); sub(/\/.*/, "", s); if (s != "" && !(s in seen)) { seen[s]; print s } }
    $0 == ENVIRON["END_LINE"] { whole = 1 }
    END { if (whole) print ENVIRON["END_LINE"] }' "$SWEEP_WORK/paths" 2>/dev/null | cat > "$SWEEP_WORK/held" &&
    sweep_whole "$SWEEP_WORK/held" && return 0
  sweep_unknown awk; return 1
}
# sweep_look <resolved-folder>: a fresh look at what is in use in it; none after
# a helper failed in this run.
sweep_look() { [ "$SWEEP_BLIND" = 0 ] && sweep_snapshot && sweep_heldnames "$1"; }
# sweep_held <resolved-folder> <name>: a process holds <folder>/<name> (after
# sweep_heldnames <folder>) or a command line names it. A path with a control
# character counts as held: lsof prints a newline in a name escaped and grep
# would split the pattern at it, so the check cannot be made. So does every
# name in a folder where lsof printed a name that cannot be read.
# Without a whole snapshot everything counts as held (sweep_unknown).
sweep_held() {
  local p
  [ "$SWEEP_KNOWN" = 1 ] || return 0
  case "$1/$2" in *[[:cntrl:]]*) return 0;; esac
  sweep_finds -Fxq -e "$2" -e $'\001' "$SWEEP_WORK/held" && return 0
  p=$(sweep_ps_name "$1/$2") && [ -n "$p" ] || { sweep_unknown perl; return 0; }
  sweep_finds -Fq -- "$p" "$SWEEP_WORK/ps" && return 0
  case "$1" in /private/tmp|/private/tmp/*|/private/var/*|/private/etc/*) sweep_finds -Fq -- "${p#/private}" "$SWEEP_WORK/ps" && return 0;; esac
  return 1
}
# sweep_ps_name <path>: the path as ps under LC_ALL=C prints it (vis(3)): each
# byte of a non-ASCII letter as M-x, M^X or \240. The name is put into that form,
# not the ps text back: a literal M-x on a command line reads the same.
sweep_ps_name() {
  local LC_ALL=C
  case "$1" in
    *[!\ -~]*)
      # shellcheck disable=SC2016 # perl code
      printf '%s' "$1" | /usr/bin/perl -pe 's/([\x80-\xff])/my $c = ord($1) & 127; $c == 32 ? "\\240" : $c < 32 ? "M^" . chr($c + 64) : $c == 127 ? "M^?" : "M-" . chr $c/ge';;
    *) printf '%s' "$1";;
  esac
}

# ---------- the batch delete (tmp-sweep, scratch-sweep)
# lsof can take a minute on a busy Mac, so one snapshot per entry does not
# keep up; and a process that opens a file for reading changes no time stamp,
# so an older snapshot cannot be checked again cheaply. So, for each batch:
#   1. snapshot; entries in use, changed or with a mount inside stay;
#   2. every other entry is renamed in its folder to .sweep-aside.<name>:
#      from here no process can open it by its path;
#   3. snapshot again: whoever opened the entry before the rename still has it
#      open now (lsof prints the new path, for a bound socket the old one);
#   4. an entry in use or written to since goes back to its name; the rest is
#      deleted.
# What remains: a process that was handed an open file by another one while
# lsof was reading, one that opens the entry by its .sweep-aside name, and
# processes of other users, which lsof does not show without root. A process
# that opens an entry of step 2 by path finds nothing, as after a delete; when
# another process holds that entry, it is back within one snapshot.
# A snapshot that fails, or any other helper (sweep_unknown), ends the deleting:
# everything aside goes back, the rest of the run is skipped, the exit is 4.
# A run killed in between leaves .sweep-aside.* entries: the next run puts them
# back first (sweep_restore_all). The rename sets the ctime of the entry
# itself, so an entry put back counts as new again for the age rule.
SWEEP_ASIDE=.sweep-aside.
SWEEP_BATCH=(); SWEEP_BATCH_MAX=200
SWEEP_BEFORE=; SWEEP_AFTER=
if [ "$SWEEP_TEST" = 1 ]; then
  SWEEP_BEFORE=${SWEEP_TEST_BEFORE_DELETE:-}; SWEEP_AFTER=${SWEEP_TEST_AFTER_ASIDE:-}
  SWEEP_BATCH_MAX=${SWEEP_TEST_BATCH:-200}
fi
SWEEP_N=0; SWEEP_TOTAL=0; SWEEP_FAILED=0; SWEEP_SKIPPED=0
# sweep_row <kib> <epoch> <action> <path>: one line of the list, counted.
sweep_row() {
  case "$3" in
    would-remove|removed) SWEEP_TOTAL=$((SWEEP_TOTAL + $1)); SWEEP_N=$((SWEEP_N + 1));;
    failed) SWEEP_FAILED=$((SWEEP_FAILED + 1));;
    skipped-no-snapshot) SWEEP_SKIPPED=$((SWEEP_SKIPPED + 1));;
  esac
  printf '%s\t%s\t%s\t%q\n' "$1" "$(sweep_iso "$2")" "$3" "$4"
}
# sweep_restore <aside>: back to its own name; stays when the name is taken.
# rename(2) through perl: mv would move it into a folder of that name.
sweep_restore() {
  local to=${1%/*}/${1##*/"$SWEEP_ASIDE"}
  { [ -e "$to" ] || [ -L "$to" ]; } && return 1
  # shellcheck disable=SC2016 # perl code
  /usr/bin/perl -e 'rename($ARGV[0], $ARGV[1]) or exit 1' "$1" "$to"
}
sweep_restore_all() { # <resolved-root>
  local a
  while IFS= read -r -d '' a; do sweep_restore "$a"; done < <(find -P "$1" -mindepth 1 -maxdepth 1 -name "$SWEEP_ASIDE*" -user "$(id -u)" -print0 2>/dev/null)
  return 0
}
# sweep_batch_start <resolved-root>: after sweep_lock, before listing.
sweep_batch_start() { SWEEP_ASIDE_ROOT=$1; sweep_restore_all "$1"; }
# sweep_batch_add <root> <ref> <entry>: queues it; a full batch runs.
sweep_batch_add() {
  SWEEP_BATCH+=("$3")
  if [ "${#SWEEP_BATCH[@]}" -ge "$SWEEP_BATCH_MAX" ]; then sweep_batch_run "$1" "$2"; fi
}
sweep_stamp() { stat -f '%i %z %Fm' -- "$1" 2>/dev/null; }
# sweep_batch_run <root> <ref>: steps 1 to 4 for the queued entries. Exits 3
# when the log fails (the exit puts back what is aside).
sweep_batch_run() {
  local root=$1 ref=$2 e a name i rc action
  local es=() ks=() ms=() ss=()
  [ "${#SWEEP_BATCH[@]}" -gt 0 ] || return 0
  if ! sweep_look "$root"; then
    for e in "${SWEEP_BATCH[@]}"; do sweep_row 0 0 skipped-no-snapshot "$e"; done
    SWEEP_BATCH=(); return 0
  fi
  for e in "${SWEEP_BATCH[@]}"; do
    name=${e##*/}; a=$root/$SWEEP_ASIDE$name
    local kib m stamp
    kib=$(sweep_kib "$e")
    m=$(stat -f %m -- "$e" 2>/dev/null) || m=0
    if sweep_held "$root" "$name"; then sweep_row "$kib" "$m" kept-held "$e"; continue; fi
    if sweep_mount_inside "$e"; then sweep_row "$kib" "$m" kept-mount "$e"; continue; fi
    [ -n "$SWEEP_BEFORE" ] && sh -c "$SWEEP_BEFORE" hook "$e"
    # Its aside name holds the leftover of a killed run: that one goes first.
    if [ -e "$a" ] || [ -L "$a" ]; then sweep_row "$kib" "$m" kept-until-next-run "$e"; continue; fi
    # Gone meanwhile, or stat failed: an empty stamp would equal a later empty one.
    stamp=$(sweep_stamp "$e") && [ -n "$stamp" ] || continue
    sweep_old "$e" "$ref" || continue
    if ! /bin/mv -- "$e" "$a" 2>/dev/null; then sweep_row "$kib" "$m" failed "$e"; continue; fi
    es+=("$e"); ks+=("$kib"); ms+=("$m"); ss+=("$stamp")
  done
  SWEEP_BATCH=()
  [ "${#es[@]}" -gt 0 ] || return 0
  if [ -n "$SWEEP_AFTER" ]; then for e in "${es[@]}"; do sh -c "$SWEEP_AFTER" hook "$e"; done; fi
  if ! sweep_look "$root"; then
    for i in "${!es[@]}"; do
      e=${es[$i]}; sweep_restore "$root/$SWEEP_ASIDE${e##*/}"
      sweep_row "${ks[$i]}" "${ms[$i]}" skipped-no-snapshot "$e"
    done
    return 0
  fi
  for i in "${!es[@]}"; do
    e=${es[$i]}; name=${e##*/}; a=$root/$SWEEP_ASIDE$name
    # The entry's own ctime is the rename's, so it is judged by its inode, size
    # and mtime, and everything below it by ctime.
    if sweep_held "$root" "$name" || sweep_held "$root" "$SWEEP_ASIDE$name" || [ "$(sweep_stamp "$a")" != "${ss[$i]}" ] \
      || ! rc=$(find -x -P "$a" -mindepth 1 -newercm "$ref" -print -quit 2>/dev/null) || [ -n "$rc" ]; then
      action=kept-held
    else
      sweep_remove "$root" 1 "$a" "${ms[$i]}" "${ks[$i]}" "$e"; rc=$?
      [ "$rc" = 3 ] && sweep_fatal_log
      if [ "$rc" = 0 ]; then action=removed; else action=failed; fi
    fi
    [ "$action" = removed ] || sweep_restore "$a"
    sweep_row "${ks[$i]}" "${ms[$i]}" "$action" "$e"
  done
}
# sweep_batch_end <what>: the summary line; exit 4 when a helper failed (what
# was skipped waits for the next night), 1 when a delete failed.
sweep_batch_end() {
  printf '%s: %s entries, %s KiB %s%s%s\n' "$SWEEP_NAME" "$SWEEP_N" "$SWEEP_TOTAL" "$1" \
    "$([ "$SWEEP_FAILED" -gt 0 ] && echo ", $SWEEP_FAILED failed")" \
    "$([ "$SWEEP_SKIPPED" -gt 0 ] && echo ", $SWEEP_SKIPPED skipped (no process snapshot)")"
  [ "$SWEEP_BLIND" = 1 ] && exit 4
  [ "$SWEEP_FAILED" = 0 ]
}

# ---------- the keep list and the task folders of ~/.pi/artifacts
# (artifacts-sweep and artifacts-archive; the rules are in the header of
# bin/artifacts-sweep). The keep list fails closed: exit 2, nothing selected.
# sweep_keep_load <keep-file> <resolved-root> <root-as-given>: reads the keep
# list into SWEEP_KEEPS (paths relative to the root) and SWEEP_KEEP_ABSENT
# (marked lines that name nothing today). The disk ignores case and Unicode
# form, a text compare does not, so a line is kept in the spelling of the disk
# (sweep_keep_add), never as typed.
SWEEP_KEEPS=(); SWEEP_KEEP_ABSENT=(); SWEEP_KEEP_ABSENT_PATHS=(); SWEEP_KEEP_FILE=; SWEEP_KEEP_ROOT=
sweep_keep_bad() { echo "$SWEEP_NAME: keep list $SWEEP_KEEP_FILE: $1; nothing selected" >&2; exit 2; }
# sweep_keep_add <path relative to the root>: adds the path as the disk spells
# it: each part is the folder entry with the same device and inode. When a part
# is a symlink, the place it leads to (inside the root) is kept too.
sweep_keep_add() {
  local k n=0
  # shellcheck disable=SC2016 # perl code
  while IFS= read -r -d '' k; do
    SWEEP_KEEPS+=("$k"); n=$((n + 1))
  done < <(/usr/bin/perl -MCwd=realpath -e '
    my ($root, $k) = @ARGV; my @r = stat $root or exit 1;
    sub spell { my $at = $root; my @out;
      for my $c (grep { $_ ne "" && $_ ne "." } split m{/}, $_[0]) {
        my @s = lstat "$at/$c" or exit 1; my $name;
        opendir(my $d, $at) or exit 1;
        while (defined(my $e = readdir $d)) {
          next if $e eq "." || $e eq "..";
          if ($e eq $c) { $name = $e; last }
          my @t = lstat "$at/$e"; $name = $e if @t && $t[0] == $s[0] && $t[1] == $s[1];
        }
        defined $name or exit 1; push @out, $name; $at .= "/$name";
      }
      return join "/", @out; }
    my @found = (spell($k)); my $to = realpath("$root/$k");
    if (defined $to && -e $to) {
      for (my ($p, $rest) = ($to, ""); $p =~ s{/([^/]*)\z}{} && $p ne ""; ) {
        $rest = $rest eq "" ? $1 : "$1/$rest"; my @s = stat $p or last;
        if ($s[0] == $r[0] && $s[1] == $r[1]) { my $t = spell($rest); push @found, $t if $t ne $found[0]; last }
      }
    }
    print map { "$_\0" } @found' "$SWEEP_KEEP_ROOT" "$1")
  [ "$n" -gt 0 ]
}
sweep_keep_load() {
  local KEEP=$1 ROOT=$2 GIVEN=$3 keep_text k orig marked bad_lines=()
  SWEEP_KEEP_FILE=$KEEP; SWEEP_KEEP_ROOT=$ROOT; SWEEP_KEEPS=(); SWEEP_KEEP_ABSENT=(); SWEEP_KEEP_ABSENT_PATHS=()
  [ -f "$KEEP" ] || sweep_keep_bad "missing"
  [ -r "$KEEP" ] || sweep_keep_bad "unreadable"
  keep_text=$(cat -- "$KEEP" 2>/dev/null && echo x) || sweep_keep_bad "unreadable"
  keep_text=${keep_text%x}
  while IFS= read -r k || [ -n "$k" ]; do
    k=${k//$'\r'/}
    while [ -n "$k" ] && case "$k" in [[:blank:]]*) true;; *) false;; esac; do k=${k#?}; done
    while [ -n "$k" ] && case "$k" in *[[:blank:]]) true;; *) false;; esac; do k=${k%?}; done
    case "$k" in ''|'#'*) continue;; esac
    orig=$k
    case "$k" in *[[:cntrl:]]*) sweep_keep_bad "control character in line: $orig";; esac
    marked=0
    if [ "${k#\?}" != "$k" ]; then
      marked=1; k=${k#\?}
      while [ -n "$k" ] && case "$k" in [[:blank:]]*) true;; *) false;; esac; do k=${k#?}; done
      case "$k" in *[*?[]*|*[[:blank:]]'#'*) sweep_keep_bad "a marked line may hold no glob character and no inline comment: $orig";; esac
    fi
    while case "$k" in *//*) true;; *) false;; esac; do k=${k//\/\//\/}; done
    # shellcheck disable=SC2088 # the literal text ~/.pi/artifacts/ in a keep line
    case "$k" in
      "$ROOT"/*) k=${k#"$ROOT"/};;
      "$GIVEN"/*) k=${k#"$GIVEN"/};;
      "$HOME/.pi/artifacts"/*) k=${k#"$HOME/.pi/artifacts"/};;
      '~/.pi/artifacts'/*) k=${k#'~/.pi/artifacts'/};;
      /*|'~'*) sweep_keep_bad "path outside the artifacts root: $orig";;
    esac
    while case "$k" in ./*) true;; *) false;; esac; do k=${k#./}; while case "$k" in /*) true;; *) false;; esac; do k=${k#/}; done; done
    while case "$k" in */) true;; *) false;; esac; do k=${k%/}; done
    case "/$k/" in //|*/../*) sweep_keep_bad "line names no folder or holds ..: $orig";; esac
    if [ -e "$ROOT/$k" ] || [ -L "$ROOT/$k" ]; then
      sweep_keep_add "$k" || sweep_keep_bad "cannot find on the disk what this line names: $orig"
    elif [ "$marked" = 1 ]; then
      SWEEP_KEEP_ABSENT+=("$orig"); SWEEP_KEEP_ABSENT_PATHS+=("$k")
    else
      bad_lines+=("$orig")
    fi
  done <<< "$keep_text"
  if [ "${#bad_lines[@]}" -gt 0 ]; then
    for k in "${bad_lines[@]}"; do echo "$SWEEP_NAME: keep list $KEEP: line names no existing path under $ROOT: $k" >&2; done
    sweep_keep_bad "${#bad_lines[@]} line(s) name no existing path"
  fi
}
sweep_keep_absent_note() { # $1 = fd: the marked lines that name nothing today, once per run
  local k
  for k in "${SWEEP_KEEP_ABSENT[@]+"${SWEEP_KEEP_ABSENT[@]}"}"; do
    printf '%s: marked keep line names nothing today (accepted, protects nothing): %s\n' "$SWEEP_NAME" "$k" >&"$1"
  done
}
sweep_kept() { # $1 = path relative to the root
  local k i
  # A marked line whose folder appeared after the list was read.
  for i in "${!SWEEP_KEEP_ABSENT_PATHS[@]}"; do
    k=${SWEEP_KEEP_ABSENT_PATHS[$i]}
    [ -e "$SWEEP_KEEP_ROOT/$k" ] || [ -L "$SWEEP_KEEP_ROOT/$k" ] || continue
    sweep_keep_add "$k" || return 0
    unset "SWEEP_KEEP_ABSENT_PATHS[$i]"
  done
  for k in "${SWEEP_KEEPS[@]+"${SWEEP_KEEPS[@]}"}"; do
    case "$1" in "$k"*) return 0;; esac
    case "$k" in "$1"/*) return 0;; esac
  done
  return 1
}
# sweep_tasks_select <resolved-root> <ref> <out>: the one selection rule of
# the task folders: directories at depth 2 outside .backup (find -P lists a
# symlinked agent folder but does not descend into it; the staging folders
# .pi-archive-* of artifacts-archive are never selected) that the keep list
# does not protect and that are old by sweep_old against <ref>; written to
# <out>, each ended by a NUL.
sweep_tasks_select() {
  local d
  find -P "$1" -mindepth 2 -maxdepth 2 -type d -print0 2>/dev/null | while IFS= read -r -d '' d; do
    case "${d#"$1"/}" in .backup/*|*/.pi-archive-*) continue;; esac
    sweep_kept "${d#"$1"/}" && continue
    sweep_old "$d" "$2" || continue
    printf '%s\0' "$d"
  done > "$3"
}
