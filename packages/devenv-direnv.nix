# devenv-direnv: devenv as direnv's `use devenv` runs it. A load that works
# prints nothing; a load that fails prints devenv's log. Any other caller gets
# devenv unchanged. modules/home.nix names it as DEVENV_BIN in direnv's direnvrc.
{ writeShellApplication, devenv, coreutils, gnugrep }:

writeShellApplication {
  name = "devenv-direnv";
  # No runtimeInputs: they would go on the PATH that devenv exports to the shell.
  text = ''
    # `use devenv` sets _DEVENV_CALLER=direnv on its one call (devenv direnvrc).
    if [ "''${_DEVENV_CALLER:-}" != direnv ]; then
      exec ${devenv}/bin/devenv "$@"
    fi
    log=$(${coreutils}/bin/mktemp "''${TMPDIR:-/tmp}/devenv-direnv.XXXXXX")
    rc=0
    ${devenv}/bin/devenv "$@" 2> "$log" || rc=$?
    if [ "$rc" -ne 0 ]; then
      # devenv prints one line per file it evaluates (957 of 1194 lines in a
      # failed load on 2026-12-01); without them the error is on the screen.
      ${gnugrep}/bin/grep -v '^  evaluating file ' "$log" >&2 || true
    fi
    ${coreutils}/bin/rm -f "$log"
    exit "$rc"
  '';
}
