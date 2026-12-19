# Home of the primary user on every host (packages, direnv); flake output
# lib.homeModule. A host calls it with its extra home modules and passes the
# module it returns to home-manager:
#   home-manager.users.<user> = nix-platform.lib.homeModule { extraImports = [ ... ]; };
{ extraImports ? [ ] }:
{ pkgs, lib, ... }:

{
  imports = extraImports;

  # Default: a host may set the stateVersion of its own install.
  home.stateVersion = lib.mkDefault "25.11";

  home.packages = with pkgs; [
    devenv
    nix-fast-build
    nixfmt
    # Fast search and inspection tools named in ~/.pi/agent/AGENTS.md (Tooling).
    ripgrep
    fd
    ast-grep
    jq
    bat
    eza
    hyperfine
    dust
    # Tools that ~/.pi/agent scripts and extensions call: magick (bin/shots-sheet),
    # lazygit, yazi, ghui and lumen (extensions/pi-*), shellcheck.
    imagemagick
    lazygit
    yazi
    shellcheck
    (callPackage ../packages/ghui { })
    # `git twig` (git-twig 0.6.0): linked worktrees with copy-on-write files.
    (callPackage ../packages/git-twig.nix { })
    # `lean` and `lake` 4.37.1: the one version formal-verification-suite v0.3.0 accepts (statechart's Lean mode and lean-check).
    (callPackage ../packages/lean.nix { })
    lumen
    # Pinned by overlays/default.nix (versions in expected-versions.nix).
    # Ahead of Homebrew, ~/.bun/bin and ~/.local/bin via /etc/zlogin (modules/darwin.nix).
    bun
    uv
    nodejs
    git
    gh
  ];

  # Writes ~/.config/direnv/lib/hm-nix-direnv.sh with nix-direnv (cached, GC-rooted envs).
  # The shell hook itself lives in /etc/zshrc (modules/darwin.nix).
  programs.direnv = {
    enable = true;
    enableZshIntegration = false;
    nix-direnv.enable = true;
    # Writes ~/.config/direnv/direnv.toml. disable_stdin points .envrc stdin at
    # /dev/null, so a slow devenv eval cannot read keys typed into a new pane (#28).
    config.global.disable_stdin = true;
    # A new shell in a project folder printed 27 lines (owner 2026-12-01: two
    # lines, "loading" and "using devenv"). hide_env_diff drops direnv's list of
    # changed variables. DEVENV_BIN is what `use devenv` runs (devenv direnvrc):
    # devenv-direnv keeps devenv's progress off the screen unless the load fails.
    # Not exported, so it stays out of the shell's environment.
    config.global.hide_env_diff = true;
    stdlib = ''
      DEVENV_BIN=${pkgs.callPackage ../packages/devenv-direnv.nix { }}/bin/devenv-direnv
    '';
  };
}
