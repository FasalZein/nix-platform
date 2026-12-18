# Home-manager module: launchd agents for the storage sweeps of
# ~/.pi/agent/bin, daily at 04:00 (owner decisions 2026-12-17 and
# 2026-12-18), and the low-space warning disk-free-alarm. Flake output
# homeModules.storageSweeps; a host turns them on by adding it to the
# extraImports of lib.homeModule. Labels org.nix-community.home.<name>.
# launchd runs a missed run once after the Mac wakes.
#   trash-expire and artifacts-archive: no agent here since 2026-12-18.
#     macOS refuses launchd jobs read access to ~/.Trash and to the external
#     SSD; the owner chose "Run them from pi, once a day": a pi session start
#     runs trash-expire --delete --days 7 and artifacts-archive --move
#     --days 14 at most once a day in the background, from the terminal that
#     already has the access (the runner lives in ~/.pi/agent). The runner
#     calls the same pinned wrapper as the launchd jobs, by a fixed path:
#       ~/.local/state/pi-storage/storage-sweep trash-expire --delete --days 7
#       ~/.local/state/pi-storage/storage-sweep artifacts-archive --move --days 14 --dest <dir>
#     (a home.file link to the wrapper; it is also on PATH through
#     home.packages). The wrapper checks the pins and runs the copy under
#     env -i HOME PATH=/usr/bin:/bin:/usr/sbin:/sbin.
#   tmp-sweep --delete --days 1: approved 2026-12-18 ("On now, leftovers
#     older than 1 day"). It deletes allowlisted, unheld leftovers of tests
#     and agents in the user temp folder and /private/tmp older than 1 day.
#   scratch-sweep --delete --days 7: approved 2026-12-18 ("7 days", "Delete
#     it"). It deletes top-level entries of ~/.pi/scratch (the per-session
#     work folders) where nothing changed for 7 days and no process holds them.
#   artifacts-sweep: no agent since 2026-12-18. ~/.pi/artifacts holds only
#     results and no job deletes there (owner decision 2026-12-18);
#     artifacts-archive (run from pi) took over the task folders, with the
#     same selection rule (lib/sweep.sh). The script stays for a listing by hand.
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
  sweepPkg = pkgs.callPackage ../packages/storage-sweep.nix { };
  sweep = lib.getExe sweepPkg;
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
    # The pinned wrapper for pi's daily runner (trash-expire, artifacts-archive).
    home.packages = [ sweepPkg ];
    home.file.".local/state/pi-storage/storage-sweep".source = sweep;
    launchd.agents.tmp-sweep = agent "tmp-sweep" [ "--delete" "--days" "1" ];
    launchd.agents.scratch-sweep = agent "scratch-sweep" [ "--delete" "--days" "7" ];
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
