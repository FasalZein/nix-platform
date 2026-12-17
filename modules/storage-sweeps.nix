# Home-manager module: three launchd agents for the storage sweeps of
# ~/.pi/agent/bin, daily at 04:00 (owner decisions 2026-12-17). Flake output
# homeModules.storageSweeps; a host turns them on by adding it to the
# extraImports of lib.homeModule. Labels org.nix-community.home.<name>.
# launchd runs a missed run once after the Mac wakes.
#   trash-expire --delete --days 7: approved (shell-guard keeps moving rm
#     targets to the Trash; this bounds the Trash to 7 days of deletes). It
#     deletes with /bin/rm -rf only top-level items of ~/.Trash whose ctime is
#     older than 7 days, after checking each resolved parent is ~/.Trash.
#   artifacts-sweep and tmp-sweep: list only. Their limits (14 days for task
#     folders, 7 for .backup, 2 for temp entries) are not approved yet; the
#     list lands in the launchd log for the owner to read. Add "--delete" to
#     their arguments once approved.
# What runs is pinned: packages/storage-sweep.nix runs a sweep only when its
# file and lib/sweep.sh match packages/storage-sweep-hashes.nix. A change in
# ~/.pi/agent/bin needs a new hash there and a rebuild (an owner step); until
# then the job logs "not run" and exits 3.
# Logs: ~/Library/Logs/<name>.log (the list), ~/.pi/artifacts/storage/<name>.log
# (one line per removal).
{ config, lib, pkgs, ... }:

let
  home = config.home.homeDirectory;
  sweep = lib.getExe (pkgs.callPackage ../packages/storage-sweep.nix { });
  # launchd does not expand $HOME, so the paths are absolute.
  agent = name: args: {
    enable = true;
    config = {
      ProgramArguments = [ sweep name ] ++ args;
      StartCalendarInterval = [{ Hour = 4; Minute = 0; }];
      ProcessType = "Background";
      LowPriorityIO = true;
      EnvironmentVariables = {
        HOME = home;
        STORAGE_SWEEP_LOG = "${home}/Library/Logs/${name}.log";
      };
      StandardOutPath = "${home}/Library/Logs/${name}.log";
      StandardErrorPath = "${home}/Library/Logs/${name}.log";
    };
  };
in
{
  launchd.agents.trash-expire = agent "trash-expire" [ "--delete" "--days" "7" ];
  launchd.agents.artifacts-sweep = agent "artifacts-sweep" [ "--days" "14" "--backup-days" "7" ];
  launchd.agents.tmp-sweep = agent "tmp-sweep" [ "--days" "2" ];
}
