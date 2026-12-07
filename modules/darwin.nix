{ config, pkgs, lib, ... }:

let
  gib = n: n * 1024 * 1024 * 1024;

  # A change to the tuned builder config is built by the running Linux builder.
  builderTuned = true;
  linuxBuilderOnDemand = pkgs.callPackage ../packages/linux-builder-on-demand.nix { };

  # Rendered env files: outside every repo and the Nix store, in one folder.
  secretsDir = "${config.users.users.tothemoon.home}/.local/state/nix-platform/secrets";
  shellEnvFile = "${secretsDir}/shell.env";
  ninerouterEnvFile = "${secretsDir}/9router.env";
  ymcqDevEnvFile = "${secretsDir}/ymcq-dev.env";

  # Worktree home (issue #30, spec worktree-home): new linked worktrees live
  # here instead of ~/Dev, which Raycast, Zed, Spotlight and dev servers watch.
  # Same APFS volume as the repos and ~/Library/pnpm/store: clonefile(2) and
  # pnpm's per-file clones work only within one volume.
  wtRoot = "${config.users.users.tothemoon.home}/Worktrees";
  wtClonefile = pkgs.callPackage ../packages/wt-clonefile.nix { };

  # The one TLA+ engine of this Mac, and the TLC engine of pstack's statechart
  # skill through its Java stand-in everystate-java (issue #29).
  everystate = pkgs.callPackage ../packages/everystate.nix { };

  # Pele 1.9.0, unpacked, for the chart page of pstack's statechart skill.
  pele = pkgs.callPackage ../packages/pele.nix { };

  # Caps a log file in place; run by the worktree-idle-sweep and supertokens-log-cap agents.
  logSizeCap = lib.getExe (pkgs.callPackage ../packages/log-size-cap.nix { });
in
{
  nixpkgs.hostPlatform = "aarch64-darwin";
  system.stateVersion = 6;
  system.primaryUser = "tothemoon";
  # home-manager reads the home directory from here.
  users.users.tothemoon.home = "/Users/tothemoon";

  # Lix, installed by the Lix installer and managed here (nix.enable = true is
  # required by nix.linux-builder).
  nix.package = pkgs.lix;

  nix.settings = {
    experimental-features = "nix-command flakes";
    trusted-users = [ "@admin" "tothemoon" ];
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

  # Hourly (owner decision 2026-10-23): stop per-worktree devenv services, such as a
  # worktree's test Postgres, that no process uses. They start again with the next
  # `devenv up`. The repositories come from the running services (owner 2026-11-24):
  # the working directory of each devenv process manager is a worktree, and git
  # names its main checkout. A new repository needs no change here.
  # Each run first caps its own log at 10 MB, emptied in place, as
  # worktrees-sweep does (see log-size-cap.nix). A run writes about 5 KB
  # (624 KB after 138 runs, 2026-11-24), so 10 MB holds about 3 months.
  launchd.user.agents.worktree-idle-sweep.serviceConfig =
    let
      home = config.users.users.tothemoon.home;
      log = "${home}/Library/Logs/worktree-idle-sweep.log";
      logMaxBytes = toString (10 * 1024 * 1024);
    in {
      ProgramArguments = [ "/bin/bash" "-c" ''
        ${logSizeCap} ${logMaxBytes} ${log} || true
        for p in $(pgrep -f '[.]devenv-wrapped daemon-processes'); do lsof -a -d cwd -p "$p" -Fn | sed -n 's/^n//p'; done |
          while IFS= read -r d; do git -C "$d" rev-parse --path-format=absolute --git-common-dir; done |
          sed 's|/\.git$||' | sort -u |
          while IFS= read -r r; do ${home}/.pi/agent/bin/worktrees-idle "$r" --stop; done
      '' ];
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      # devenv from the user profile; lsof from /usr/sbin.
      EnvironmentVariables = {
        HOME = home;
        PATH = "/etc/profiles/per-user/tothemoon/bin:/run/current-system/sw/bin:/usr/bin:/bin:/usr/sbin";
      };
      StandardOutPath = log;
      StandardErrorPath = log;
    };

  # 9router AI gateway on 127.0.0.1:20128, native instead of Docker (owner
  # decision 2026-10-23). Label org.nixos.9router. Secrets stay out of the
  # store: env-file-exec exports the 4 secrets from ninerouterEnvFile (rendered
  # by secrets-render below) at start. Data stays in ~/.9router.
  launchd.user.agents."9router".serviceConfig =
    let
      home = config.users.users.tothemoon.home;
      ninerouter = pkgs.callPackage ../packages/9router.nix { };
      envFileExec = pkgs.callPackage ../packages/env-file-exec.nix { };
      baseUrl = "http://localhost:20128";
      # Both agents start at login. The first render retries for about 2
      # minutes when the network is down (4 attempts, 30 s apart), so 9router
      # waits up to 300 s, as secrets-refresh does. Then it exits with a log
      # line, and KeepAlive starts it again (and it waits again) after
      # launchd's 10 s throttle. A file from an earlier login is used at once.
      maxWaitSeconds = "300";
    in {
      # ProcessType Interactive: without it launchd puts the job in the utility
      # class, which macOS keeps on the 4 efficiency cores when they are busy
      # (measured 2026-12-07, ~/.pi/artifacts/pi-lean/load-diagnosis/REPORT.md).
      # Agents wait on this service, so it runs like an app.
      ProcessType = "Interactive";
      ProgramArguments = [ (lib.getExe envFileExec) ninerouterEnvFile maxWaitSeconds (lib.getExe ninerouter) ];
      RunAtLoad = true;
      KeepAlive = true;
      EnvironmentVariables = {
        HOME = home;
        DATA_DIR = "${home}/.9router";
        PORT = "20128";
        HOSTNAME = "127.0.0.1";
        NODE_ENV = "production";
        BASE_URL = baseUrl;
        NEXT_PUBLIC_BASE_URL = baseUrl;
        PATH = "/usr/bin:/bin:/usr/sbin";
      };
      StandardOutPath = "${home}/Library/Logs/9router.log";
      StandardErrorPath = "${home}/Library/Logs/9router.log";
    };

  # Dev Postgres for bayland-portfolio-v1 on localhost:5433, native instead of
  # Docker/OrbStack (owner decision 2026-10-28: OrbStack's Docker hung after a
  # lid close). Label org.nixos.postgresql (nix-darwin services.postgresql, a
  # user agent: RunAtLoad, KeepAlive). Its first start runs initdb. The
  # data folder is outside every repo and keeps the major in its name, so a
  # new major gets a new folder (pg_upgrade or dump/restore). Settings replace
  # postgresql.conf on every start; ALTER SYSTEM still works through
  # postgresql.auto.conf. The module also adds psql, pg_dump and the other
  # client tools to the system profile.
  services.postgresql =
    let home = config.users.users.tothemoon.home;
    in {
      enable = true;
      # postgresql_17 through the overlay; expected-versions.nix pins its version.
      package = pkgs.postgresql;
      port = 5433;
      dataDir = "${home}/.local/state/nix-platform/postgresql-17";
      initdbArgs = [
        # Dev-only password 'postgres', the one every repo doc URL uses
        # (postgresql://postgres:postgres@localhost:5433/postgres). It is no
        # secret, so a store file is fine here.
        "--pwfile=${pkgs.writeText "postgres-dev-password" "postgres"}"
        "--auth-host=scram-sha-256"
        # The Docker cluster is UTF8 with glibc en_US.utf8 collation. macOS libc
        # en_US.UTF-8 collates near byte order, so ICU en-US is the closer match.
        "--encoding=UTF8"
        "--locale=en_US.UTF-8"
        "--locale-provider=icu"
        "--icu-locale=en-US"
      ];
      # Above the module's defaults (local peer, host md5). enableTCPIP stays
      # false: listen_addresses = localhost (127.0.0.1 and ::1) only.
      authentication = ''
        host all all 127.0.0.1/32 scram-sha-256
        host all all ::1/128      scram-sha-256
      '';
      # Timestamps in each line: the module default "[%p] " expects journald.
      logLinePrefix = "%m [%p] ";
      settings = {
        # Logging as docker-compose.yml in bayland-portfolio-v1 declares it:
        # files in <dataDir>/pg_log, daily rotation, statements over 1 s.
        logging_collector = true;
        log_directory = "pg_log";
        log_filename = "postgresql-%Y-%m-%d_%H%M%S.log";
        log_rotation_age = "1d";
        log_rotation_size = "100MB";
        log_truncate_on_rotation = true;
        log_min_duration_statement = 1000;
        # Values the Docker cluster has (read 2026-10-28). initdb writes the
        # locale and time zone lines into postgresql.conf, which the module
        # replaces, so they are set here.
        TimeZone = "Etc/UTC";
        log_timezone = "Etc/UTC";
        DateStyle = "ISO, MDY";
        lc_messages = "en_US.UTF-8";
        lc_monetary = "en_US.UTF-8";
        lc_numeric = "en_US.UTF-8";
        lc_time = "en_US.UTF-8";
        default_text_search_config = "pg_catalog.english";
        max_connections = 100;
        shared_buffers = "128MB";
        max_wal_size = "1GB";
        min_wal_size = "80MB";
      };
    };
  # Start-up errors before the logging collector runs (a busy port, a bad
  # data folder) go here; launchd retries every 10 s while KeepAlive holds.
  launchd.user.agents.postgresql.serviceConfig =
    let home = config.users.users.tothemoon.home;
    in {
      # ProcessType Interactive: without it launchd puts the job in the utility
      # class, which macOS keeps on the 4 efficiency cores when they are busy
      # (measured 2026-12-07, ~/.pi/artifacts/pi-lean/load-diagnosis/REPORT.md).
      # Agents wait on this service, so it runs like an app.
      ProcessType = "Interactive";
      StandardOutPath = "${home}/Library/Logs/postgresql.log";
      StandardErrorPath = "${home}/Library/Logs/postgresql.log";
    };

  # SuperTokens core (auth service of bayland-platform) on 127.0.0.1:3567,
  # native instead of OrbStack (owner decision 2026-11-02). Label
  # org.nixos.supertokens. It stores its data in the `supertokens` database of
  # the Postgres above. The config lives in the store: the values match
  # bayland-platform docker/local/supertokens/config.yaml (the container's
  # effective config on 2026-11-02), with these changes: host 127.0.0.1 (the
  # container listened on 0.0.0.0 inside its own network), Postgres on
  # localhost:5433, and logs on stdout ("null"), so launchd writes them to the
  # log file. api_keys must equal SUPERTOKENS_API_KEY in bayland-platform
  # apps/api/start_server.py. The API key and the password are local dev
  # values from that repo, no secrets.
  # Start order: when Postgres is not ready, the core does not exit. It tries
  # again about every 10 s for up to 60 minutes and opens its port when the
  # database answers (tested 2026-11-02). If it gives up and exits, KeepAlive
  # starts it again after launchd's 10 s throttle.
  # This agent replaced the OrbStack container bayland-platform-supertokens-local
  # (same port 3567); bayland-platform scripts/local-infra-up.sh no longer
  # starts it. Keep the container stopped, for rollback only.
  launchd.user.agents.supertokens.serviceConfig =
    let
      home = config.users.users.tothemoon.home;
      supertokens = pkgs.callPackage ../packages/supertokens.nix { };
      supertokensConfig = pkgs.writeText "supertokens-config.yaml" ''
        core_config_version: 0
        port: 3567
        host: "127.0.0.1"
        api_keys: "changeme-supertokens-api-key"
        disable_telemetry: true
        info_log_path: "null"
        error_log_path: "null"

        postgresql_config_version: 0
        postgresql_host: "localhost"
        postgresql_port: ${toString config.services.postgresql.port}
        postgresql_user: "postgres"
        postgresql_password: "postgres"
        postgresql_database_name: "supertokens"
      '';
    in {
      # ProcessType Interactive: without it launchd puts the job in the utility
      # class, which macOS keeps on the 4 efficiency cores when they are busy
      # (measured 2026-12-07, ~/.pi/artifacts/pi-lean/load-diagnosis/REPORT.md).
      # Agents wait on this service, so it runs like an app.
      ProcessType = "Interactive";
      ProgramArguments = [ (lib.getExe supertokens) "${supertokensConfig}" ];
      RunAtLoad = true;
      KeepAlive = true;
      EnvironmentVariables = {
        HOME = home;
        # Writable install folder, Java temp files and JNA libraries; outside
        # every repo. launchd does not expand $HOME, so the path is absolute.
        SUPERTOKENS_STATE_DIR = "${home}/.local/state/nix-platform/supertokens";
        # mkdir and ln for the wrapper script.
        PATH = "/usr/bin:/bin";
      };
      StandardOutPath = "${home}/Library/Logs/supertokens.log";
      StandardErrorPath = "${home}/Library/Logs/supertokens.log";
    };

  # Size cap for supertokens.log (owner decision 2026-11-02): every hour the
  # agent empties the file in place when it is larger than 100 MB and keeps
  # no old copy. 100 MB is log_rotation_size of services.postgresql above;
  # 3600 s is the StartInterval of worktree-idle-sweep (owner decision
  # 2026-10-23). The core logs little in normal use (the container wrote 14
  # lines, about 1 KB, in its first 1.5 h); growth comes mainly from retry
  # error traces while Postgres is down. 9router.log could use the same agent
  # later. Label org.nixos.supertokens-log-cap.
  launchd.user.agents.supertokens-log-cap.serviceConfig =
    let
      home = config.users.users.tothemoon.home;
      maxBytes = toString (100 * 1024 * 1024);
    in {
      ProgramArguments = [
        logSizeCap
        maxBytes
        "${home}/Library/Logs/supertokens.log"
      ];
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      # Errors only (the script prints nothing on success).
      StandardErrorPath = "${home}/Library/Logs/supertokens-log-cap.log";
    };

  # Memory history (issue #27): on 2026-11-03 at 12:13 many apps and agents
  # died and no memory record existed to rule memory in or out. Label
  # org.nixos.memory-sampler. Every 30 s the agent appends one line (time,
  # memory_pressure free %, swap used, top 10 processes by RSS) to
  # memory-sampler.log. One run takes about 0.05 s wall time and 0.05 s CPU
  # (measured 2026-11-03). One line is about 350 bytes, so about 1 MB a day.
  # A log over 10 MB moves to memory-sampler.log.1 (one old copy), which keeps
  # 10 to 20 days. launchd skips runs while the Mac sleeps.
  launchd.user.agents.memory-sampler.serviceConfig =
    let
      home = config.users.users.tothemoon.home;
      maxBytes = toString (10 * 1024 * 1024);
    in {
      ProgramArguments = [
        (lib.getExe (pkgs.callPackage ../packages/memory-sampler.nix { }))
        "${home}/Library/Logs/memory-sampler.log"
        maxBytes
      ];
      RunAtLoad = true;
      StartInterval = 30;
      ProcessType = "Background";
      LowPriorityIO = true;
      # memory_pressure and ps in /usr/bin and /bin, sysctl in /usr/sbin.
      EnvironmentVariables.PATH = "/usr/bin:/bin:/usr/sbin";
      # Errors only (samples go to the log file named above).
      StandardErrorPath = "${home}/Library/Logs/memory-sampler-error.log";
    };

  # Secrets (ADR 0003). Label org.nixos.secrets-render. At login the agent
  # renders each env template (Deadbolt references only) through
  # `deadbolt run` into its rendered env file in secretsDir (mode 0400, folder
  # 0700, excluded from Time Machine). deadbolt runs without a terminal and
  # with stdin from /dev/null, so it never prompts: while Deadbolt is locked
  # the render fails and keeps the last good file of that target.
  # `secrets-refresh` restarts the agent. Values never enter the store.
  launchd.user.agents.secrets-render.serviceConfig =
    let home = config.users.users.tothemoon.home;
    in {
      ProgramArguments = [
        (lib.getExe (pkgs.callPackage ../packages/secrets-render.nix { }))
        "${../secrets/shell.env.tpl}" shellEnvFile
        "${../secrets/9router.env.tpl}" ninerouterEnvFile
        "${../secrets/ymcq-dev.env.tpl}" ymcqDevEnvFile
      ];
      RunAtLoad = true;
      EnvironmentVariables = {
        HOME = home;
        # No update notices in the render log.
        DEADBOLT_NO_UPDATE_CHECK = "1";
        # deadbolt from Deadbolt.app (~/.local/bin/deadbolt links to the CLI in
        # the app bundle; not from nix); tmutil from /usr/bin.
        PATH = "${home}/.local/bin:/usr/bin:/bin:/usr/sbin";
      };
      StandardOutPath = "${home}/Library/Logs/secrets-render.log";
      StandardErrorPath = "${home}/Library/Logs/secrets-render.log";
    };
  environment.systemPackages = [
    (pkgs.callPackage ../packages/secrets-refresh.nix { })
    # `wt-clonefile SRC DST`: whole-directory clonefile(2), for `wt new`.
    wtClonefile
    # everystate and its Java stand-in everystate-java (issue #29).
    everystate
    # ts-gate: landmines lint that the agent harness runs on each commit (report only).
    (pkgs.callPackage ../packages/ts-gate { })
    # 2password on PATH: the owner still uses its CLI for 1Password lookups.
    # It replaces the bun global copy. The secrets of this repository no
    # longer use it (ADR 0003).
    (pkgs.callPackage ../packages/2password { })
  ];
  # /etc/zshenv runs for every zsh, interactive or not; ~/.zshenv and ~/.zshrc stay untouched.
  programs.zsh.shellInit = builtins.replaceStrings [ "@shellEnvFile@" ] [ shellEnvFile ]
    (builtins.readFile ../secrets/load-shell-secrets.zsh);

  # aarch64-linux builds for local CI and NixOS VM tests.
  nix.linux-builder = {
    enable = true;
    ephemeral = true;
    maxJobs = 2;
  } // lib.optionalAttrs builderTuned {
    config = {
      virtualisation.cores = 6;
      virtualisation.darwin-builder.memorySize = 12 * 1024;  # MiB
      virtualisation.darwin-builder.diskSize = 80 * 1024;    # MiB
    };
  };

  # Key-only SSH login to this Mac (owner decision 2026-10-26). Remote Login listens on
  # every network, including public Wi-Fi; phone access (Moshi pairing keys, then mosh)
  # and agents use keys. sshd takes the first value per option, and 100-macos.conf
  # sets neither option, so these win.
  services.openssh.extraConfig = ''
    PasswordAuthentication no
    KbdInteractiveAuthentication no
  '';

  # On-demand builder (owner decision 2026-10-24): the VM no longer runs while
  # idle. The first ssh to linux-builder (nix-daemon dispatching an
  # aarch64-linux build) starts it through the ProxyCommand below and waits
  # for the guest sshd; a timer stops it after 30 idle minutes. Only host-side
  # launchd and ssh settings change, so the VM package needs no rebuild.
  launchd.daemons.linux-builder.serviceConfig = {
    KeepAlive = lib.mkForce false;
    RunAtLoad = lib.mkForce false;
  };
  # ssh takes the first value per option and reads ssh_config.d in lexical
  # order, so this file adds ProxyCommand ahead of nix-darwin's 100-linux-builder.conf.
  environment.etc."ssh/ssh_config.d/099-linux-builder-on-demand.conf".text = ''
    Host linux-builder
      ProxyCommand ${lib.getExe linuxBuilderOnDemand} wake 127.0.0.1 %p
  '';
  launchd.daemons.linux-builder-idle-stop.serviceConfig = {
    ProgramArguments = [ (lib.getExe linuxBuilderOnDemand) "reap" ];
    StartInterval = 300;
    ProcessType = "Background";
    StandardOutPath = "/var/log/linux-builder-idle-stop.log";
    StandardErrorPath = "/var/log/linux-builder-idle-stop.log";
  };

  # Interactive zsh startup: ~/.zshrc (oh-my-zsh) runs compinit and powerlevel10k
  # sets the prompt, so /etc/zshrc runs neither. The global compinit cost about
  # 0.8 s of a 2.5 s traced login shell (compaudit scan), and every Herdr/hc pane
  # starts `zsh -lic` (owner 2026-12-07, trace by session t92). enableCompletion
  # stays on: it installs nix-zsh-completions, and /etc/zshenv still puts every
  # Nix profile's share/zsh/site-functions on fpath for oh-my-zsh's compinit.
  # bashcompinit goes too: no startup file calls `complete` (checked 2026-12-07).
  programs.zsh.enableGlobalCompInit = false;
  programs.zsh.enableBashCompletion = false;
  programs.zsh.promptInit = "";

  # direnv hook in /etc/zshrc, so ~/.zshrc stays untouched.
  # pi runs at normal priority (owner 2026-12-07). The utility QoS clamp of
  # 2026-11-17 (`taskpolicy -c utility` in a zsh function `pi`) kept pi and
  # every process below it on the 4 efficiency cores: 9 to 28 times slower
  # while the 10 performance cores were 34 to 39 % busy (evidence:
  # ~/.pi/artifacts/pi-lean/load-diagnosis/REPORT.md). Do not wrap pi again.
  # restic-backup [plan]: one Backrest backup by hand; the call returns when the
  # backup ends. The schedule of plan mac-home-nightly is disabled (owner
  # 2026-11-17: backups run when the Mac is free). Backrest is a Homebrew
  # service with its API on loopback; restic runs inside that daemon.
  programs.zsh.interactiveShellInit = ''
    eval "$(${pkgs.direnv}/bin/direnv hook zsh)"
    restic-backup() {
      local plan="mac-home-nightly" out
      [ -n "$1" ] && plan="$1"
      if pgrep -f 'restic backup' >/dev/null; then
        echo "restic-backup: a backup is already running"; return 1
      fi
      echo "restic-backup: plan $plan started at $(date +%H:%M); this call returns when the backup ends"
      out=$(curl -sS -X POST -H 'Content-Type: application/json' -d "{\"value\":\"$plan\"}" http://127.0.0.1:9898/v1.Backrest/Backup) || {
        echo "restic-backup: Backrest does not answer on 127.0.0.1:9898 (brew services start backrest)"; return 1
      }
      case "$out" in
        *'"code"'*) echo "restic-backup: failed: $out"; return 1 ;;
        *) echo "restic-backup: done at $(date +%H:%M)" ;;
      esac
    }
  '' + builtins.replaceStrings [ "@darwinVersionJson@" "@platformRepo@" ]
    [ "/run/current-system/darwin-version.json" "${config.users.users.tothemoon.home}/Dev/nix-platform" ]
    (builtins.readFile ./stale-system-notice.zsh);

  # Nix profile dirs first in login zsh. ~/.zprofile and ~/.zshrc prepend
  # Homebrew, ~/.bun/bin and ~/.local/bin after /etc/zshenv sets PATH; zsh
  # reads /etc/zlogin after ~/.zshrc, so ~/.zshrc stays untouched. nix-darwin
  # does not generate /etc/zlogin (modules/programs/zsh), so we own it here.
  # Only login shells read it (Terminal, herdr panes); a nested interactive
  # zsh re-runs ~/.zshrc and puts those dirs in front again.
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
    NPM_CONFIG_PREFIX = "${config.users.users.tothemoon.home}/.npm-global";
    # Read by `wt` and the env-wrap extension. home.sessionVariables would not
    # reach shells: home-manager writes hm-session-vars.sh, but its zsh
    # integration is off and no zsh startup file sources it (checked 2026-11-10).
    WT_ROOT = wtRoot;
    # TLC engine for pstack's statechart skill (issue #29). statechart uses
    # TLA2TOOLS as the classpath and spawns JAVA without a shell; with
    # TLA2TOOLS set it never calls npx. everystate-java ignores the jar and
    # the other JVM flags, so the path need not exist; it must end in .jar.
    # Agents test that both are set in their shell (verification-briefs.md),
    # so they are global, as WT_ROOT is, and not only in a statechart wrapper.
    # JAVA is a generic name. Checked 2026-11-10: no script in the Nix
    # profiles, /opt/homebrew/bin, ~/.local/bin, ~/.bun/bin or this repo reads
    # $JAVA except supertokens-core, whose wrapper sets JAVA itself (--set).
    # No JDK is on PATH (/usr/bin/java finds no runtime; Homebrew openjdk is
    # keg-only). Java launchers and Gradle/Maven read JAVA_HOME or JAVACMD,
    # which stay unset. Revisit if a tool that reads $JAVA is installed.
    JAVA = lib.getExe' everystate "everystate-java";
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
  system.activationScripts.postActivation.text = ''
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
    "${config.users.users.tothemoon.home}/.pi/agent/bin"
    "${config.users.users.tothemoon.home}/.npm-global/bin"
    "${pkgs.coreutils}/bin"
  ];

  # Homebrew stays unmanaged for now; move casks into homebrew.casks later.
}
