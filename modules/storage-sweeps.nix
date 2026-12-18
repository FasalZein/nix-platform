# Home-manager module: three launchd agents for the storage sweeps of
# ~/.pi/agent/bin, daily at 04:00 (owner decisions 2026-12-17 and
# 2026-12-18), and the low-space warning disk-free-alarm. Flake output
# homeModules.storageSweeps; a host turns them on by adding it to the
# extraImports of lib.homeModule. Labels org.nix-community.home.<name>.
# launchd runs a missed run once after the Mac wakes.
#   trash-expire --delete --days 7: approved (shell-guard keeps moving rm
#     targets to the Trash; this bounds the Trash to 7 days of deletes). It
#     deletes with /bin/rm -rf only top-level items of ~/.Trash whose ctime is
#     older than 7 days, after checking each resolved parent is ~/.Trash.
#   tmp-sweep --delete --days 1: approved 2026-12-18 ("On now, leftovers
#     older than 1 day"). It deletes allowlisted, unheld leftovers of tests
#     and agents in the user temp folder and /private/tmp older than 1 day.
#   artifacts-sweep: list only. Its limits (14 days for task folders, 7 for
#     .backup) are not approved yet; the list lands in the launchd log for the
#     owner to read. Add "--delete" to its arguments once approved.
#   disk-free-alarm (packages/disk-free-alarm.nix): every 600 s and at load,
#     a macOS notification when /System/Volumes/Data has less free space than
#     storageSweeps.diskFreeAlarm.limitGiB (owner decision 2026-12-18), then
#     hourly while it stays under. It deletes nothing; its log and state are
#     ~/.pi/artifacts/storage/disk-free-alarm.{log,state}.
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
  alarm = lib.getExe (pkgs.callPackage ../packages/disk-free-alarm.nix { });
in
{
  options.storageSweeps.diskFreeAlarm.limitGiB = lib.mkOption {
    type = lib.types.ints.positive;
    default = 50;
    description = ''
      disk-free-alarm warns when /System/Volumes/Data has less free space than
      this many GiB, as df counts it (1024-byte blocks). The owner chose
      "50 GB" on 2026-12-18.
    '';
  };

  config = {
    launchd.agents.trash-expire = agent "trash-expire" [ "--delete" "--days" "7" ];
    launchd.agents.artifacts-sweep = agent "artifacts-sweep" [ "--days" "14" "--backup-days" "7" ];
    launchd.agents.tmp-sweep = agent "tmp-sweep" [ "--delete" "--days" "1" ];
    # No StandardOutPath: the job writes only its own log and state file.
    launchd.agents.disk-free-alarm = {
      enable = true;
      config = {
        ProgramArguments = [ alarm (toString config.storageSweeps.diskFreeAlarm.limitGiB) ];
        StartInterval = 600;
        RunAtLoad = true;
        ProcessType = "Background";
        EnvironmentVariables.HOME = home;
      };
    };
  };
}
