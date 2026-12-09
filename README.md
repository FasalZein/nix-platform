# nix-platform

Shared Nix for every repository and for the owner's Macs (Lix): pinned tools in an overlay, a devenv module, packages, and nix-darwin/home-manager modules that hosts import. Public, so repositories and CI import it without a token (ADR 0002). The host configurations themselves (users, hostnames, launchd agents, firewall rules, secret references) are in a separate private repository (ADR 0005).

Decisions: `docs/adr/`; tickets are GitHub issues.

## Flake outputs

- `overlays.default`, `devenvModules.default` and the `nixpkgs` input: what repositories import (below).
- `packages.aarch64-darwin.*`: tools and service programs the hosts install; each has a check.
- `darwinModules.common` (modules/common.nix): nix-darwin settings every host shares (Lix, store upkeep, agent tools, shell variables, PATH order). The host sets `system.primaryUser` and `users.users.<primaryUser>.home`; the module names no user.
- `lib.homeModule` (modules/home.nix): a function `{ extraImports ? [ ] }` that returns the home-manager module of the primary user (packages, direnv).
- `darwinConfigurations.example`: a placeholder host built only from the shared modules, for the check `shared-modules-system`.

Inputs `nixpkgs`, `nix-darwin` and `home-manager` are the pins hosts follow. A change to a shared module changes every host: build the hosts against the change before pushing (in the host repository: `--override-input nix-platform git+file://$HOME/Dev/nix-platform`).

## Shared overlay and devenv module

- `overlays.default` (overlays/default.nix) pins bun, node (majors 22 and 24; the default `nodejs` is 24), uv, and postgres. Rust stays per repo in `rust-toolchain.toml`; pnpm stays in `package.json` `packageManager`.
- `devenvModules.default` (devenv/devenv.nix) holds settings every repo shares. Repos enable their own languages.
- `nix flake check` runs every check in `checks.aarch64-darwin` (flake.nix): `pin-drift` fails when a pinned tool (each Node major too) reports a version other than `expected-versions.nix`, `shared-modules-system` builds a placeholder host (`darwinConfigurations.example`, user `example`) from the shared host modules, and the others build and test each package.

Repo template (`devenv.yaml`). The platform repository is public (ADR 0002), so the `github:` reference needs no token.

```yaml
inputs:
  nix-platform:
    url: github:FasalZein/nix-platform
    overlays:
      - default
  nixpkgs:
    follows: nix-platform/nixpkgs
imports:
  - nix-platform/devenv
```

The repo picks its Node major in `devenv.nix`: `pkgs.nodejs_22` (22.23.4) or `pkgs.nodejs_24` (24.22.2). Always set `languages.javascript.package`: without it, devenv uses `pkgs.nodejs-slim`, which has no npm and which pin-drift does not check. corepack runs the `packageManager` version from `package.json`.

```nix
{ pkgs, ... }:
{
  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_22;
    corepack.enable = true;
  };
}
```

Check: `devenv shell -- node --version` prints the version of the chosen major.

Add `.envrc` with `eval "$(devenv direnvrc)"` and `use devenv`, then run `direnv allow`. After a push here, run `devenv update` in each repo to pick up the change.
