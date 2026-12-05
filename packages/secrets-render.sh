# Renders env templates (Deadbolt references) into their rendered env files
# through the deadbolt CLI from PATH (Deadbolt.app). Used by the secrets-render
# login agent in modules/darwin.nix; `secrets-refresh` restarts that agent.
#
# Usage: secrets-render TEMPLATE TARGET [TEMPLATE TARGET ...]
#   TEMPLATE  env template: NAME=deadbolt://vault/item/field lines, plain
#             NAME=value lines and comments
#   TARGET    rendered env file; its folder becomes owner-only and is
#             excluded from Time Machine
#
# Each target is replaced atomically with mode 0400. A failed render keeps the
# last good file of that target; the other targets still render. One
# `deadbolt run` call per template and attempt, with stdin from /dev/null, so
# deadbolt never prompts: a locked store fails at once (exit 3). The log
# (stdout) holds names, counts and errors, never a value (deadbolt's errors
# name items and fields only). The last log line is a summary of the run.
#
# Internal step: secrets-render --write TEMPLATE OUT runs under
# `deadbolt run --env-file TEMPLATE`. It writes each reference line as
# NAME="value" from its environment, escaped as \\ \" \n \r (the escapes that
# secrets/load-shell-secrets.zsh undoes), and copies every other line as it
# is. It writes the file directly: deadbolt masks values only in stdout and
# stderr.

write_env() {
  local line name value
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^([A-Za-z_][A-Za-z0-9_]*)=deadbolt:// ]]; then
      name=${BASH_REMATCH[1]}
      value=${!name-}
      value=${value//\\/\\\\}
      value=${value//\"/\\\"}
      value=${value//$'\n'/\\n}
      value=${value//$'\r'/\\r}
      printf '%s="%s"\n' "$name" "$value"
    else
      printf '%s\n' "$line"
    fi
  done <"$1" >"$2"
}

if [[ ${1-} == --write ]]; then
  set -euo pipefail
  if (($# != 3)); then
    echo "usage: secrets-render --write TEMPLATE OUT" >&2
    exit 2
  fi
  write_env "$2" "$3"
  exit 0
fi

if (($# == 0 || $# % 2 != 0)); then
  echo "usage: secrets-render TEMPLATE TARGET [TEMPLATE TARGET ...]" >&2
  exit 2
fi
templates=()
targets=()
while (($#)); do
  templates+=("$1")
  targets+=("$2")
  shift 2
done
# Bounded retries cover a network that is not up yet at login.
attempts=${RENDER_ATTEMPTS:-4}
retry_seconds=${RENDER_RETRY_SECONDS:-30}

log() { printf '%s secrets-render: %s\n' "$(date -u +%FT%TZ)" "$*"; }

umask 077
names_re='^[A-Za-z_][A-Za-z0-9_]*'
# This script, run again by bash for the --write step under deadbolt run.
self=${BASH_SOURCE[0]}
locked=0
scratches=()
trap 'rm -rf "${scratches[@]}"' EXIT

for target in "${targets[@]}"; do
  dir=$(dirname "$target")
  mkdir -p "$dir"
  chmod 700 "$dir"
  # Sticky exclusion (an extended attribute on the folder); needs no sudo.
  if ! tmutil isexcluded "$dir" | grep -q '^\[Excluded\]'; then
    tmutil addexclusion "$dir" || log "warning: Time Machine exclusion failed for $dir"
  fi
done

describe_last_good() {
  if [ -f "$1" ]; then
    # Rendered references are the quoted lines; plain lines are copied as they are.
    echo "last good file kept ($(grep -cE "$names_re=\"" "$1" || true) variables, $(stat -f '%Sm' -t '%FT%T%z' "$1"))"
  else
    echo "no rendered file yet"
  fi
}

# Renders pair $1 once. Returns non-zero and sets err when it fails.
render_one() {
  local template=${templates[$1]} target=${targets[$1]} expected rendered scratch tmp code
  expected=$(grep -cE "$names_re=deadbolt://" "$template" || true)
  # Renders inside a scratch folder that is always removed.
  scratch=$(mktemp -d "$(dirname "$target")/.render.XXXXXX")
  scratches+=("$scratch")
  tmp=$scratch/$(basename "$target")
  if ! command -v deadbolt >/dev/null; then
    err="deadbolt not found on PATH ($PATH)"
    return 1
  fi
  code=0
  err=$(deadbolt run --env-file "$template" -- "$BASH" "$self" --write "$template" "$tmp" \
    </dev/null 2>&1 >/dev/null) || code=$?
  if ((code == 3)); then
    err="Deadbolt is locked (exit 3)"
    locked=1
    return 1
  elif ((code != 0)); then
    err="deadbolt run exited $code: $err"
    return 1
  fi
  # Every reference must give a non-empty value.
  rendered=$(grep -cE "$names_re=\".+\"$" "$tmp" || true)
  if [ "$rendered" != "$expected" ]; then
    err="only $rendered of $expected variables have a value"
    return 1
  fi
  # render_one runs inside an if, where set -e is off: check the install step.
  if ! { chmod 400 "$tmp" && mv -f "$tmp" "$target"; }; then
    err="could not install the rendered file"
    return 1
  fi
  log "rendered $rendered of $expected variables into $target (attempt $attempt)"
}

pending=("${!targets[@]}")
for ((attempt = 1; attempt <= attempts; attempt++)); do
  failed=()
  for i in "${pending[@]}"; do
    if ! render_one "$i"; then
      log "attempt $attempt of $attempts failed for ${targets[$i]}: $err"
      failed+=("$i")
    fi
  done
  pending=("${failed[@]}")
  ((${#pending[@]} == 0)) && break
  # A locked store stays locked until the owner unlocks it: no retry.
  ((locked)) && break
  if ((attempt < attempts)); then sleep "$retry_seconds"; fi
done

for i in "${pending[@]}"; do
  log "render failed for ${targets[$i]}; $(describe_last_good "${targets[$i]}")"
done
total=${#targets[@]}
summary="done: $((total - ${#pending[@]})) of $total files rendered"
if ((${#pending[@]} > 0 && locked)); then
  summary+="; Deadbolt is locked: run deadbolt unlock, then secrets-refresh"
fi
log "$summary"
((${#pending[@]} == 0))
