# Login-agent renderer for env templates; the logic is in secrets-render.sh.
# Used by modules/darwin.nix. deadbolt comes from PATH (Deadbolt.app installs
# it as ~/.local/bin/deadbolt; not from nix); osascript and tmutil from /usr/bin.
{ writeShellApplication }:

writeShellApplication {
  name = "secrets-render";
  text = builtins.readFile ./secrets-render.sh;
}
