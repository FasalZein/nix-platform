# The platform stays public; host configurations move to a private repository

Status: accepted (2026-12-09). Partly supersedes ADR 0002: the platform stays public, but the host layout no longer lives in it.

ADR 0002 made the whole repository public and accepted that the host layout (user name, home paths, launchd agents) became public too. The owner now wants machine details private. Consumer repositories still import this flake without a token, as `github:FasalZein/nix-platform` or `git+https`. They use `overlays.default`, the `devenv/` folder and the `nixpkgs` input (their devenv.yaml), and these stay as they were. So we took ADR 0002's first rejected option: a public shared flake and a private host repository.

## Boundary

Public, here: what repositories and hosts consume and what names no machine.
- `overlays/`, `expected-versions.nix`, `devenv/`, `flake.lock` (the pins every consumer follows).
- `packages/` and their checks: programs, not machine settings. Their comments still say "modules/darwin.nix" for the host module that runs them; changing those comments would change the hashes of the built scripts.
- Shared host modules, as flake outputs: `darwinModules.common` (modules/common.nix) and `lib.homeModule` (modules/home.nix, a function `{ extraImports ? [ ] }`). A host sets `system.primaryUser` and `users.users.<primaryUser>.home`; the module reads every user path from them.
- `secrets/load-shell-secrets.zsh` and `secrets/loader-fixture.bash`: the generic loader and its test fixture.
- `darwinConfigurations.example`: a placeholder host (user `example`) that the check `shared-modules-system` builds.

Private, in the host repository (nix-hosts): anything that names a user, hostname, home path, address range or rule, secret reference or a launchd agent of a specific Mac.
- The darwinConfigurations of every Mac, their host modules (the former modules/darwin.nix and the modules of other hosts), modules/worktrees-sweep.nix (names the user's profile path), modules/stale-system-notice.zsh (names the host).
- The env templates (secrets/*.tpl): which secrets one Mac renders.
- Host checks (each host's system, host security checks, stale-system-notice), host install and daily-use docs, docs/specs/nix-phase2.md (it describes the owner's Mac), and host ADRs.

nix-hosts takes this flake as an input and follows its nixpkgs, nix-darwin and home-manager, so the hosts and every repository keep one set of pins. Host modules get this flake as the module argument `platform` and build packages by path with the host's own pkgs.

## Consequences

- Moving the code changed no built system: with the recorded revision forced to one value, the existing Mac's system built from nix-hosts has the same store path as before the split.
- The existing Mac's details (user name, home paths, launchd agents, env-template references) stay in this repository's public git history. The split stops new details from being published; it does not remove old ones, and history is not rewritten.
- A change to a shared module or a package a host uses can break a host that this repository's checks do not build. Before pushing such a change, build the hosts against it in nix-hosts with `--override-input nix-platform git+file://$HOME/Dev/nix-platform`.
- Hosts get nix-platform from public GitHub at the revision in nix-hosts' flake.lock, so a host switch needs that revision pushed here first.
- ADR 0004 is a host ADR and lives in the host repository; its number is taken here.
