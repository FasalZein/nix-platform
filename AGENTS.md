# nix-platform

- Public repository (ADR 0002, ADR 0005): shared overlay, pins, devenv module, packages and host modules. No user name, hostname, home path, address range, secret reference or launchd agent of a specific Mac goes here; host configurations live in the private host repository (~/Dev/nix-hosts).
- When a pin changes (overlays/default.nix, packages/ghui or flake.lock), update expected-versions.nix in the same commit and run `nix flake check`. It also builds a placeholder host from the shared modules (check `shared-modules-system`).
- A change to modules/common.nix, modules/home.nix or a package a host uses changes the hosts: run `nix flake check --override-input nix-platform git+file://$HOME/Dev/nix-platform` in ~/Dev/nix-hosts before pushing.
- Repositories import `overlays.default`, `devenv/` and the `nixpkgs` input (devenv.yaml); keep those outputs and paths stable.
