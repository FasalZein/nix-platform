# nix-darwin settings every host shares (flake output darwinModules.common):
# Lix and the Nix store upkeep, the agent tools (wt-clonefile, ts-gate, Pele), the global shell variables they read, WT_ROOT, the direnv
# hook and the PATH order. It names no user, host or address: the host module
# that imports it sets system.primaryUser and users.users.<primaryUser>.home,
# and every user path here comes from them. Host configurations live in a
# separate private repository (ADR 0005). The priorities below (mkBefore,
# mkAfter) keep each merged list and script in the order it had when this
# code lived in one host module, so hosts build to the same system.
{ config, pkgs, lib, ... }:

let
  gib = n: n * 1024 * 1024 * 1024;

  home = config.users.users.${config.system.primaryUser}.home;

  # Worktree home (issue #30, spec worktree-home): new linked worktrees live
  # here instead of ~/Dev, which Raycast, Zed, Spotlight and dev servers watch.
  # Same APFS volume as the repos and ~/Library/pnpm/store: clonefile(2) and
  # pnpm's per-file clones work only within one volume.
  wtRoot = "${home}/Worktrees";
  wtClonefile = pkgs.callPackage ../packages/wt-clonefile.nix { };

  # The Java stand-in of formal-verification-suite (edxeth), run live from its
  # clone, as the suite runs it (owner decision 2026-12-19, which replaces the
  # Nix everystate 0.4.3 engine of 2026-11-30). It picks the everystate that a
  # project's package.json pins, else ~/.local/share/everystate/everystate, and
  # answers --which FOLDER for implicit-to-explicit. Not a Nix copy: the skills
  # run from the same clone, so the launcher cannot drift from them.
  everystateJava = "${home}/Dev/formal-verification-suite/bin/everystate-java";

  # Pele 1.9.0, unpacked, for the chart page of pstack's statechart skill.
  pele = pkgs.callPackage ../packages/pele.nix { };
in
{
  # Defaults: a host may set its own platform and the stateVersion of its install.
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-darwin";
  system.stateVersion = lib.mkDefault 6;

  # Lix, installed by the Lix installer and managed here (nix.enable = true is
  # required by nix.linux-builder).
  nix.package = pkgs.lix;

  nix.settings = {
    experimental-features = "nix-command flakes";
    # mkBefore: ahead of nix-darwin's "root", as when this lived in modules/darwin.nix.
    trusted-users = lib.mkBefore [ "@admin" config.system.primaryUser ];
    # No build limit (owner 2026-11-24): one job per core, and a job may use every core.
    max-jobs = "auto";
    cores = 0;
    # Garbage-collect during builds when free space drops under 5 GiB,
    # until 20 GiB are free. The limit must stay under the disk's usual free
    # space: at 20 GiB with 18 GiB free (2026-12-07), every devenv load ran a
    # collection of 11 to 37 s and deleted the built shell env.
    min-free = gib 5;
    max-free = gib 20;
    extra-substituters = [ "https://devenv.cachix.org" ];
    extra-trusted-public-keys = [ "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=" ];
  };

  nix.gc = {
    automatic = true;
    interval = [{ Weekday = 0; Hour = 3; Minute = 0; }];
    options = "--delete-older-than 14d";
  };
  nix.optimise = {
    automatic = true;
    interval = [{ Weekday = 0; Hour = 4; Minute = 0; }];
  };
  # Store maintenance yields to interactive work: efficiency cores, low I/O priority.
  launchd.daemons.nix-gc.serviceConfig = { ProcessType = "Background"; LowPriorityIO = true; };
  launchd.daemons.nix-optimise.serviceConfig = { ProcessType = "Background"; LowPriorityIO = true; };

  # Order 1500 (lib.mkAfter): after nix-darwin's own packages, where they were
  # when this list lived in one host module. A host may put its own packages
  # at 1499 and 1501 around them.
  environment.systemPackages = lib.mkAfter [
    # `wt-clonefile SRC DST`: whole-directory clonefile(2), for `wt new`.
    wtClonefile
    # ts-gate: landmines lint that the agent harness runs on each commit (report only).
    (pkgs.callPackage ../packages/ts-gate { })
  ];

  # direnv hook in /etc/zshrc, so ~/.zshrc stays untouched. No newline at the
  # end: types.lines joins a host's lib.mkAfter text with one newline.
  programs.zsh.interactiveShellInit = "eval \"$(${pkgs.direnv}/bin/direnv hook zsh)\"";

  # A new shell that inherits __NIX_DARWIN_SET_ENVIRONMENT_DONE skips
  # environment.variables, so every pane of a terminal server started before the
  # 2026-12-19 switch still gets the Nix everystate-java, which has no --which.
  # Only that old value is replaced: any other JAVA (devenv, one command) stays.
  # mkBefore and one trailing newline: a host's own text follows on a new line.
  programs.zsh.shellInit = lib.mkBefore ''
    case "''${JAVA-}" in
      /nix/store/*-everystate-*/bin/everystate-java) export JAVA=${lib.escapeShellArg everystateJava} ;;
    esac
  '';

  # Nix profile dirs first in login zsh. ~/.zprofile and ~/.zshrc prepend
  # Homebrew, ~/.bun/bin and ~/.local/bin after /etc/zshenv sets PATH; zsh
  # reads /etc/zlogin after ~/.zshrc, so ~/.zshrc stays untouched. nix-darwin
  # does not generate /etc/zlogin (modules/programs/zsh), so we own it here.
  # Only login shells read it (Terminal, herdr panes); a nested interactive
  # zsh re-runs ~/.zshrc and puts those dirs in front again.
  # The file's first line still names modules/darwin.nix, where this block
  # lived; changing it would change every host's built system.
  environment.etc."zlogin".text = ''
    # /etc/zlogin: generated by nix-platform (modules/darwin.nix).
    () {
      local -a nix_dirs
      nix_dirs=(${lib.concatMapStringsSep " " (p: ''"${p}/bin"'') config.environment.profiles})
      # Keep only the Nix dirs PATH already has, in profile order.
      nix_dirs=(''${nix_dirs:*path})
      path=($nix_dirs ''${path:|nix_dirs})
    }
  '';

  # Default caps for every shell, including agent shells. Without a cap each
  # vitest run starts cores-1 workers.
  environment.variables = {
    VITEST_MAX_WORKERS = "4";
    CARGO_BUILD_JOBS = "4";
    # The Nix npm's default global prefix is inside the read-only store, so
    # `npm i -g` needs a user prefix. Homebrew globals stay where they are.
    NPM_CONFIG_PREFIX = "${home}/.npm-global";
    # Read by `wt` and the env-wrap extension. home.sessionVariables would not
    # reach shells: home-manager writes hm-session-vars.sh, but its zsh
    # integration is off and no zsh startup file sources it (checked 2026-11-10).
    WT_ROOT = wtRoot;
    # TLC engine for the statechart skill of formal-verification-suite: it
    # spawns JAVA without a shell and stops with exit 2 unless both JAVA and
    # TLA2TOOLS are set. everystate-java ignores the jar and the other JVM
    # flags, so the path need not exist.
    # Agents test that both are set in their shell (verification-briefs.md),
    # so they are global, as WT_ROOT is, and not only in a statechart wrapper.
    # JAVA is a generic name. Checked 2026-11-10: no script in the Nix
    # profiles, /opt/homebrew/bin, ~/.local/bin, ~/.bun/bin or this repo reads
    # $JAVA except supertokens-core, whose wrapper sets JAVA itself (--set).
    # No JDK is on PATH (/usr/bin/java finds no runtime; Homebrew openjdk is
    # keg-only). Java launchers and Gradle/Maven read JAVA_HOME or JAVACMD,
    # which stay unset. Revisit if a tool that reads $JAVA is installed.
    JAVA = everystateJava;
    TLA2TOOLS = "/nonexistent/tla2tools.jar";
    # Pele for the chart page of pstack's statechart skill: the folder of the
    # unpacked npm package (dist/pele.js, package.json). With it set the skill
    # installs nothing (owner decision 2026-12-07). Global for the same reason
    # as JAVA and TLA2TOOLS: agents run the skill from any shell.
    STATECHART_PELE = "${pele}";
  };

  # Creates WT_ROOT at every switch. Activation runs as root, but mkdir runs
  # as the user (sudo, as nix-darwin's home-manager step does), so no root
  # operation acts on a path the user can swap for a symlink (no root chown).
  # A symlink, a folder owned by another user (for example root after an
  # interrupted switch) or a folder on another volume is left alone with a
  # warning: clonefile(2) and pnpm clones need the volume of the home folder.
  # Spotlight: no declarative exclusion passed the mdfind check on macOS 27.0
  # (2026-11-10). Each probe was a new folder under ~ with one uniquely named
  # file; a plain folder under ~ was indexed within about 80 s (control).
  # - .metadata_never_index file in the folder, created before the file:
  #   indexed (mdfind found the file). Recent macOS ignores the marker.
  # - mdutil -i off <folder>: "Error: invalid operation", exit 1; the file was
  #   indexed. mdutil works on volumes only.
  # - Folder name ending in .noindex: not indexed after 3 minutes. Not usable:
  #   the root name is fixed as Worktrees (spec decision D1).
  # - Spotlight Privacy list (System Settings): works, ~/Dev is on it and
  #   mdfind finds no file under ~/Dev. Not declarative: the list lives in
  #   root-only /System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist,
  #   which mds owns; editing it was not tested. Manual step in README.md.
  # mkBefore: ahead of home-manager's activation, as when this lived in modules/darwin.nix.
  system.activationScripts.postActivation.text = lib.mkBefore ''
    wt_root=${lib.escapeShellArg wtRoot}
    wt_user=${lib.escapeShellArg config.system.primaryUser}
    home_dir=${lib.escapeShellArg config.users.users.${config.system.primaryUser}.home}
    as_user=(/usr/bin/sudo --user="$wt_user" --set-home)
    if [ ! -e "$wt_root" ] && [ ! -L "$wt_root" ]; then
      "''${as_user[@]}" /bin/mkdir -m 0755 "$wt_root" \
        || echo "warning: could not create $wt_root as $wt_user" >&2
    fi
    if [ -L "$wt_root" ]; then
      echo "warning: $wt_root is a symlink; WT_ROOT must be a real folder on the home volume" >&2
    elif [ -d "$wt_root" ]; then
      owner=$(/usr/bin/stat -f %Su "$wt_root")
      if [ "$owner" != "$wt_user" ]; then
        echo "warning: $wt_root is owned by $owner, not $wt_user; fix: sudo chown $wt_user:staff $wt_root" >&2
      fi
      if [ "$(/usr/bin/stat -f %d "$wt_root")" != "$(/usr/bin/stat -f %d "$home_dir")" ]; then
        echo "warning: $wt_root is on another volume than $home_dir; clonefile will fail (EXDEV)" >&2
      fi
    fi
  '';

  # GNU coreutils after /usr/bin and /bin (mkAfter = order 1500; the system
  # dirs use 1200). Missing commands (timeout, nproc) resolve to GNU; stat,
  # date and mktemp keep their BSD flags. Not in a profile, so it stays last.
  # Globals from `npm i -g` (NPM_CONFIG_PREFIX above) come just before it.
  # ~/.pi/agent/bin holds the agent tools every repo uses (heavy, wt, ralph-lane).
  # pi adds it only to its own env; a pi started in a direnv-loaded shell loses it
  # when env-wrap restores the pre-direnv PATH. Home Manager zsh integration is off,
  # so home.sessionPath would not reach shells; systemPath reaches every zsh.
  environment.systemPath = lib.mkAfter [
    "${home}/.pi/agent/bin"
    "${home}/.npm-global/bin"
    "${pkgs.coreutils}/bin"
  ];
}
