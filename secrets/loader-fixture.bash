# Fixture for the flake check shell-secrets-loader (secrets/load-shell-secrets.zsh
# round trip). Writes an env template with one deadbolt:// reference per value,
# the expected bytes of each value as hex, and a bash file that sets the values
# (as `deadbolt run` sets them for the --write step of secrets-render).
# Usage: bash loader-fixture.bash TEMPLATE EXPECTED VALUES
set -euo pipefail
declare -A values=(
  [PLAIN]='abc123XYZ'
  [POOL]='key-one,key-two,key-three'
  [DOLLAR]='a$HOME$(id)${PATH}b'
  [BACKTICK]='x`id`y'
  [QUOTES]="he said \"hi\" it's"
  [BACKSLASH]='C:\path\n-not-newline\'
  [NEWLINE]=$'line1\nline2\rend'
  [SPACES]='  padded  '
  [UNICODE]='ключ✓'
  [EQUALS]='a=b==c'
)
names=(PLAIN POOL DOLLAR BACKTICK QUOTES BACKSLASH NEWLINE SPACES UNICODE EQUALS)
{
  echo '# comment line stays literal'
  for n in "${names[@]}"; do echo "$n=deadbolt://vault/$n/credential"; done
} > "$1"
for n in "${names[@]}"; do
  printf '%s %s\n' "$n" "$(printf '%s' "${values[$n]}" | od -An -tx1 | tr -d ' \n')"
done > "$2"
for n in "${names[@]}"; do printf '%s=%q\n' "$n" "${values[$n]}"; done > "$3"
