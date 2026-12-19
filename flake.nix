{
  description = "nix-platform: shared Nix pins, overlay, devenv module, packages and nix-darwin/home-manager modules";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, nix-darwin, home-manager, ... }:
  let
    # Checks and packages run on aarch64-darwin only; the overlay itself works on every system.
    system = "aarch64-darwin";
    pkgs = import nixpkgs { inherit system; overlays = [ self.overlays.default ]; };
    expected = import ./expected-versions.nix;
  in {
    overlays.default = import ./overlays/default.nix;

    devenvModules.default = ./devenv/devenv.nix;

    # Shared host modules (ADR 0005). The host configurations that import them
    # live in a private repository. darwinModules.common needs the host to set
    # system.primaryUser and users.users.<primaryUser>.home.
    darwinModules.common = ./modules/common.nix;
    # A function: { extraImports ? [ ] } -> home-manager module for the primary user.
    lib.homeModule = import ./modules/home.nix;
    # Opt-in: launchd agents for the storage sweeps of ~/.pi/agent/bin (tmp-sweep
    # and scratch-sweep with --delete; trash-expire and artifacts-archive run
    # from pi since 2026-12-18) and the low-space
    # warning disk-free-alarm. A host adds it to
    # the extraImports of lib.homeModule.
    homeModules.storageSweeps = ./modules/storage-sweeps.nix;

    packages.${system} = {
      inherit (pkgs) bun nodejs nodejs_22 nodejs_24 uv postgresql;
      # Run by the launchd agent in a host module (private host repository).
      "9router" = pkgs.callPackage ./packages/9router.nix { };
      # Run by the linux-builder ProxyCommand and idle timer in a host module (private host repository).
      linux-builder-on-demand = pkgs.callPackage ./packages/linux-builder-on-demand.nix { };
      # Installed on PATH by a host module (private host repository): the owner's 2password CLI for 1Password lookups.
      "2password" = pkgs.callPackage ./packages/2password { };
      # Run by the secrets-render login agent in a host module (private host repository).
      secrets-render = pkgs.callPackage ./packages/secrets-render.nix { };
      secrets-refresh = pkgs.callPackage ./packages/secrets-refresh.nix { };
      # Run by the 9router launchd agent in a host module (private host repository).
      env-file-exec = pkgs.callPackage ./packages/env-file-exec.nix { };
      # Run by the supertokens-log-cap launchd agent in a host module (private host repository).
      log-size-cap = pkgs.callPackage ./packages/log-size-cap.nix { };
      # Run by the supertokens launchd agent in a host module (private host repository).
      supertokens = pkgs.callPackage ./packages/supertokens.nix { };
      # Run by the memory-sampler launchd agent in a host module (private host repository).
      memory-sampler = pkgs.callPackage ./packages/memory-sampler.nix { };
      # Installed by environment.systemPackages in a host module (private host repository), for `wt new`.
      wt-clonefile = pkgs.callPackage ./packages/wt-clonefile.nix { };
      # Run by the worktrees-sweep launchd agent of a host (private host repository).
      worktrees-sweep = pkgs.callPackage ./packages/worktrees-sweep.nix { };
      # Run by the launchd agents of homeModules.storageSweeps (modules/storage-sweeps.nix).
      storage-sweep = pkgs.callPackage ./packages/storage-sweep.nix { };
      # Run by the disk-free-alarm launchd agent of homeModules.storageSweeps.
      disk-free-alarm = pkgs.callPackage ./packages/disk-free-alarm.nix { };
      # The TLA+ engine; installed, with everystate-java as JAVA, in a host module (private host repository).
      everystate = pkgs.callPackage ./packages/everystate.nix { };
      # Report-only landmines lint for agent commits; installed in a host module (private host repository).
      ts-gate = pkgs.callPackage ./packages/ts-gate { };
      # ghui 0.9.1 over nixpkgs' older ghui; installed by home.packages in modules/home.nix.
      ghui = pkgs.callPackage ./packages/ghui { };
      # `git twig`: worktrees with copy-on-write; installed by home.packages in modules/home.nix.
      git-twig = pkgs.callPackage ./packages/git-twig.nix { };
      # devenv for direnv's `use devenv`, quiet when the load works; named in modules/home.nix.
      devenv-direnv = pkgs.callPackage ./packages/devenv-direnv.nix { };
      # Lean 4.37.1, the one version formal-verification-suite v0.3.0 accepts; installed by home.packages in modules/home.nix.
      lean = pkgs.callPackage ./packages/lean.nix { };
      # Pele 1.9.0 for the statechart skill's chart page; its folder is STATECHART_PELE in a host module (private host repository).
      pele = pkgs.callPackage ./packages/pele.nix { };
    };

    # Fails when a pinned tool reports a version other than expected-versions.nix.
    checks.${system} = {
      pin-drift = pkgs.runCommand "pin-drift" { } ''
        fail=0
        check() {
          if [ "$2" = "$3" ]; then echo "ok   $1 $2"
          else echo "DRIFT $1: got '$2', expected '$3' (expected-versions.nix)"; fail=1; fi
        }
        check bun "$(${pkgs.bun}/bin/bun --version)" "${expected.bun}"
        check nodejs "$(${pkgs.nodejs}/bin/node --version)" "v${expected.nodejs_24}"
        check nodejs_22 "$(${pkgs.nodejs_22}/bin/node --version)" "v${expected.nodejs_22}"
        check nodejs_24 "$(${pkgs.nodejs_24}/bin/node --version)" "v${expected.nodejs_24}"
        check uv "$(${pkgs.uv}/bin/uv --version | cut -d' ' -f2)" "${expected.uv}"
        check postgresql "$(${pkgs.postgresql}/bin/postgres --version | cut -d' ' -f3)" "${expected.postgresql}"
        check ghui "$(${pkgs.lib.getExe self.packages.${system}.ghui} --version)" "${expected.ghui}"
        [ "$fail" = 0 ] && touch $out
      '';
      # Evaluates and builds a whole system from the shared modules
      # (home-manager, launchd plists, activation scripts), so a broken shared
      # module fails the check (#32). Host systems are checked in the private
      # host repository (ADR 0005).
      shared-modules-system = self.darwinConfigurations.example.system;
      # Builds the package; the tarball hash pins the app version.
      "9router" = self.packages.${system}."9router";
      # writeShellApplication runs shellcheck on the script.
      linux-builder-on-demand = self.packages.${system}.linux-builder-on-demand;
      # The npm tarball hash and package-lock.json pin 2password and its dependencies.
      "2password" = self.packages.${system}."2password";
      secrets-render = self.packages.${system}.secrets-render;
      secrets-refresh = self.packages.${system}.secrets-refresh;
      env-file-exec = self.packages.${system}.env-file-exec;
      # writeShellApplication runs shellcheck on the script.
      worktrees-sweep = self.packages.${system}.worktrees-sweep;
      # writeShellApplication runs shellcheck on the script.
      storage-sweep = self.packages.${system}.storage-sweep;
      # The pin: a sweep whose content differs from storage-sweep-hashes.nix is
      # not run (exit 3, nothing executed); a name outside the three exits 64.
      storage-sweep-pin = pkgs.runCommand "storage-sweep-pin" { } ''
        export HOME=$PWD/home TMPDIR=$PWD
        mkdir -p $HOME/.pi/agent/bin/lib $HOME/.pi/artifacts/storage
        printf '#!/bin/bash\ntouch %s/ran\n' "$PWD" > $HOME/.pi/agent/bin/trash-expire
        printf '# shellcheck shell=bash\n' > $HOME/.pi/agent/bin/lib/sweep.sh
        rc=0
        ${self.packages.${system}.storage-sweep}/bin/storage-sweep trash-expire --delete > out 2>&1 || rc=$?
        cat out
        [ "$rc" = 3 ]
        grep -q 'not run' out
        [ ! -e ran ]
        rc=0
        ${self.packages.${system}.storage-sweep}/bin/storage-sweep rm > out 2>&1 || rc=$?
        [ "$rc" = 64 ]
        touch $out
      '';
      # The second pin and the notice: with the sweep's hash right and lib/sweep.sh
      # changed, nothing runs (exit 3) and a notification is posted; with both
      # right the sweep runs, and its non-zero exit posts its last error line.
      storage-sweep-pin-lib =
        let
          sweepText = "#!/bin/bash\ntouch \"$HOME/ran\"\necho 'artifacts-sweep: keep list: line names no existing path under /x: w/t-gl*' >&2\nexit 2\n";
          libText = "# shellcheck shell=bash\n";
          sweepFile = pkgs.writeText "fake-sweep" sweepText;
          libFile = pkgs.writeText "fake-lib" libText;
          fakeNotifier = pkgs.writeShellScript "fake-notifier" ''printf '%s\n' "$@" >> "$NOTIFY_LOG"'';
          wrap = lib: (pkgs.callPackage ./packages/storage-sweep.nix {
            notifier = "${fakeNotifier}";
            storageSweepHashes = {
              "trash-expire" = "unused"; "tmp-sweep" = "unused";
              "scratch-sweep" = "unused"; "artifacts-archive" = "unused";
              "artifacts-sweep" = builtins.hashString "sha256" sweepText;
              "lib/sweep.sh" = builtins.hashString "sha256" lib;
            };
          });
          libWrong = wrap "# another lib\n";
          libRight = wrap libText;
        in
        pkgs.runCommand "storage-sweep-pin-lib" { } ''
          export HOME=$PWD/home TMPDIR=$PWD NOTIFY_LOG=$PWD/notices
          mkdir -p $HOME/.pi/agent/bin/lib $HOME/.pi/artifacts/storage
          cp ${sweepFile} $HOME/.pi/agent/bin/artifacts-sweep
          cp ${libFile} $HOME/.pi/agent/bin/lib/sweep.sh
          rc=0
          ${libWrong}/bin/storage-sweep artifacts-sweep > out 2>&1 || rc=$?
          cat out
          [ "$rc" = 3 ]
          grep -q 'lib/sweep.sh has sha256 .*not run' out
          [ ! -e $HOME/ran ]
          grep -q 'artifacts-sweep exited 3: not run' notices
          rc=0
          ${libRight}/bin/storage-sweep artifacts-sweep > out 2>&1 || rc=$?
          cat out notices
          [ "$rc" = 2 ]
          [ -e $HOME/ran ]
          grep -q 'artifacts-sweep exited 2: artifacts-sweep: keep list: line names no existing path under /x: w/t-gl\*' notices
          touch $out
        '';
      # The two jobs of 2026-12-18 go through the same pin: scratch-sweep and
      # artifacts-archive each run (with their arguments, under a cleared
      # environment) only when their copy and lib/sweep.sh match; a changed
      # copy is not run (exit 3) and posts a notice; a non-zero exit of the job
      # posts its last error line.
      storage-sweep-new-jobs =
        let
          jobText = name: "#!/bin/bash\nprintf '%s|' \"$@\" > \"$HOME/ran-" + name + "\"\nenv > \"$HOME/env-" + name + "\"\necho '" + name + ": cannot read /Volumes/X: Operation not permitted' >&2\nexit 2\n";
          libText = "# shellcheck shell=bash\n";
          fakeNotifier = pkgs.writeShellScript "fake-notifier" ''printf '%s\n' "$@" >> "$NOTIFY_LOG"'';
          wrap = pkgs.callPackage ./packages/storage-sweep.nix {
            notifier = "${fakeNotifier}";
            storageSweepHashes = {
              "trash-expire" = "unused"; "tmp-sweep" = "unused"; "artifacts-sweep" = "unused";
              "scratch-sweep" = builtins.hashString "sha256" (jobText "scratch-sweep");
              "artifacts-archive" = builtins.hashString "sha256" (jobText "artifacts-archive");
              "lib/sweep.sh" = builtins.hashString "sha256" libText;
            };
          };
          scratchFile = pkgs.writeText "fake-scratch" (jobText "scratch-sweep");
          archiveFile = pkgs.writeText "fake-archive" (jobText "artifacts-archive");
          libFile = pkgs.writeText "fake-lib" libText;
        in
        pkgs.runCommand "storage-sweep-new-jobs" { } ''
          export HOME=$PWD/home TMPDIR=$PWD NOTIFY_LOG=$PWD/notices SWEEP_TEST=1
          mkdir -p $HOME/.pi/agent/bin/lib $HOME/.pi/artifacts/storage
          touch notices
          cp ${scratchFile} $HOME/.pi/agent/bin/scratch-sweep
          cp ${archiveFile} $HOME/.pi/agent/bin/artifacts-archive
          cp ${libFile} $HOME/.pi/agent/bin/lib/sweep.sh
          rc=0
          ${wrap}/bin/storage-sweep scratch-sweep --delete --days 7 > out 2>&1 || rc=$?
          cat out
          [ "$rc" = 2 ]
          [ "$(cat $HOME/ran-scratch-sweep)" = "--delete|--days|7|" ]
          ! grep -q SWEEP_TEST $HOME/env-scratch-sweep
          grep -q 'scratch-sweep exited 2: scratch-sweep: cannot read /Volumes/X: Operation not permitted' notices
          rc=0
          ${wrap}/bin/storage-sweep artifacts-archive --move --days 14 --dest "/Volumes/A B/pi-artifacts" > out 2>&1 || rc=$?
          [ "$rc" = 2 ]
          [ "$(cat $HOME/ran-artifacts-archive)" = "--move|--days|14|--dest|/Volumes/A B/pi-artifacts|" ]
          # A changed copy is not run.
          rm $HOME/ran-artifacts-archive
          chmod u+w $HOME/.pi/agent/bin/artifacts-archive
          echo '# changed' >> $HOME/.pi/agent/bin/artifacts-archive
          rc=0
          ${wrap}/bin/storage-sweep artifacts-archive --move > out 2>&1 || rc=$?
          cat out
          [ "$rc" = 3 ]
          grep -q 'not run' out
          [ ! -e $HOME/ran-artifacts-archive ]
          grep -q 'artifacts-archive exited 3: not run' notices
          touch $out
        '';
      # The module: launchd runs tmp-sweep, scratch-sweep and disk-free-alarm;
      # trash-expire and artifacts-archive run from pi (owner 2026-12-18)
      # through the same wrapper, linked at ~/.local/state/pi-storage/storage-sweep
      # and on PATH; artifacts-sweep has no agent.
      storage-sweeps-module =
        let
          cfg = (pkgs.lib.evalModules {
            modules = [
              ./modules/storage-sweeps.nix
              {
                options.home.homeDirectory = pkgs.lib.mkOption { type = pkgs.lib.types.str; };
                options.home.packages = pkgs.lib.mkOption { type = pkgs.lib.types.listOf pkgs.lib.types.package; default = [ ]; };
                options.home.file = pkgs.lib.mkOption { type = pkgs.lib.types.attrsOf pkgs.lib.types.anything; default = { }; };
                options.launchd.agents = pkgs.lib.mkOption { type = pkgs.lib.types.attrsOf pkgs.lib.types.anything; default = { }; };
                config.home.homeDirectory = "/Users/u";
                config._module.args.pkgs = pkgs;
              }
            ];
          }).config;
          agents = cfg.launchd.agents;
          wrapper = (builtins.head cfg.home.packages);
          args = a: builtins.tail (builtins.tail a.config.ProgramArguments);
          ok =
            builtins.attrNames agents == [ "disk-free-alarm" "scratch-sweep" "tmp-sweep" ]
            && args agents.scratch-sweep == [ "--delete" "--days" "7" ]
            && agents.scratch-sweep.config.StartCalendarInterval == [{ Hour = 4; Minute = 0; }]
            && args agents.tmp-sweep == [ "--delete" "--days" "1" ]
            # pi's daily runner: the same pinned wrapper at a fixed path and on PATH.
            && cfg.home.file.".local/state/pi-storage/storage-sweep".source == builtins.head agents.tmp-sweep.config.ProgramArguments
            && "${wrapper}/bin/storage-sweep" == builtins.head agents.tmp-sweep.config.ProgramArguments;
        in
        assert ok; pkgs.runCommand "storage-sweeps-module" { } "touch $out";
      # writeShellApplication runs shellcheck on the script.
      disk-free-alarm = self.packages.${system}.disk-free-alarm;
      # disk-free-alarm with a fake df, notifier and clock (build arguments; the
      # real job takes none of them from the environment), limit 50 GiB:
      # above, no notice; falling under, one; again within the hour, none;
      # after an hour, one more; back above, a log line and an empty state;
      # df printing nothing readable or failing, a notice.
      disk-free-alarm-run =
        let
          fakeDf = pkgs.writeShellScript "fake-df" ''
            [ "$1 $2" = "-kP /System/Volumes/Data" ] || { echo "fake-df: args $*" >&2; exit 9; }
            cat "$DF_OUT"
            exit "$(cat "$DF_RC")"
          '';
          fakeNotifier = pkgs.writeShellScript "fake-notifier" ''printf '%s\n' "$@" >> "$NOTIFY_LOG"'';
          fakeClock = pkgs.writeShellScript "fake-clock" ''cat "$NOW_FILE"'';
          alarm = pkgs.callPackage ./packages/disk-free-alarm.nix {
            df = "${fakeDf}";
            notifier = "${fakeNotifier}";
            clock = "${fakeClock}";
          };
        in
        pkgs.runCommand "disk-free-alarm-run" { } ''
          export HOME=$PWD/home NOTIFY_LOG=$PWD/notices DF_OUT=$PWD/df.out DF_RC=$PWD/df.rc NOW_FILE=$PWD/now
          mkdir -p $HOME
          touch notices
          dir=$HOME/.pi/artifacts/storage
          gib=1048576
          df_avail() {
            printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 971350180 900000000 %s 95%% /System/Volumes/Data\n' "$1" > df.out
            echo 0 > df.rc
          }
          run() { echo "$1" > now; rc=0; ${alarm}/bin/disk-free-alarm 50 || rc=$?; }
          count() { grep -c "$1" notices || true; }
          # Above the limit: no notice, no write.
          df_avail $((60 * gib)); run 1000000
          [ "$rc" = 0 ]; [ ! -s notices ]; [ ! -e $dir ]
          # Exactly at the limit counts as above.
          df_avail $((50 * gib)); run 1000100
          [ ! -s notices ]
          # Falling under: one notice naming the GB and where to look.
          df_avail $((20 * gib)); run 1000600
          [ "$rc" = 0 ]
          [ "$(count 'Only 20.0 GB free on /System/Volumes/Data (limit 50 GB). Look in ~/.pi/artifacts/storage/')" = 1 ]
          [ "$(count 'display notification')" = 1 ]
          grep -q 'below_since=1000600' $dir/disk-free-alarm.state
          [ "$(wc -l < $dir/disk-free-alarm.log)" = 1 ]
          # Within the hour: none.
          df_avail $((19 * gib)); run 1004199
          [ "$(count 'GB free')" = 1 ]
          # After an hour: one more.
          run 1004200
          [ "$(count 'GB free')" = 2 ]
          [ "$(count 'Only 19.0 GB free')" = 1 ]
          [ "$(wc -l < $dir/disk-free-alarm.log)" = 2 ]
          # Back above: a log line, the state cleared, no notice.
          df_avail $((70 * gib)); run 1004800
          [ "$(count 'GB free')" = 2 ]
          [ "$(wc -l < $dir/disk-free-alarm.log)" = 3 ]
          tail -n 1 $dir/disk-free-alarm.log | grep -q '70.0 GB free on /System/Volumes/Data, back above the limit of 50 GB'
          [ ! -s $dir/disk-free-alarm.state ]
          # Falling under again warns at once.
          df_avail $((10 * gib)); run 1005400
          [ "$(count 'GB free')" = 3 ]
          df_avail $((70 * gib)); run 1006000
          # Unreadable df output: a notice.
          printf 'garbage\n' > df.out; echo 0 > df.rc; run 1006600
          [ "$rc" = 2 ]
          [ "$(count 'Could not read the free space of /System/Volumes/Data')" = 1 ]
          # df failing: a notice too, after the hour (within it, none).
          printf 'df: /System/Volumes/Data: No such file or directory\n' > df.out; echo 1 > df.rc
          run 1006700
          [ "$(count 'Could not read')" = 1 ]
          run 1010200
          [ "$(count 'Could not read')" = 2 ]
          grep -q 'df exited 1: df: /System/Volumes/Data: No such file or directory' notices
          # A non-numeric available column is unreadable, not zero.
          df_avail 12x; run 1013800
          [ "$(count 'Could not read')" = 3 ]
          # No other file was written.
          [ "$(ls -A $HOME)" = .pi ]
          [ "$(ls -A $dir | tr '\n' ' ')" = "disk-free-alarm.log disk-free-alarm.state " ]
          cat notices $dir/disk-free-alarm.log
          touch $out
        '';
      # everystate-java, spawned as statechart spawns $JAVA (one executable,
      # no shell, -cp <jar> tlc2.TLC -tool ...; the jar path need not exist),
      # finds the violated invariant and prints TLC's trace in -tool form, the
      # form statechart's frontends (messages.ts, verdict.ts, trace.ts) read.
      # Expected lines from a run of everystate 0.4.3 on this spec.
      everystate = pkgs.runCommand "everystate-check" { } ''
        printf '%s\n' '---- MODULE Pick ----' 'VARIABLE x' 'Init == x = 0' \
          "Set(v) == x = 0 /\\ x' = v" 'Next == \E v \in {1, 2} : Set(v)' \
          'Zero == x = 0' '====' > Pick.tla
        printf '%s\n' 'INIT Init' 'NEXT Next' 'INVARIANT Zero' > Pick.cfg
        rc=0
        ${self.packages.${system}.everystate}/bin/everystate-java -cp /nonexistent/tla2tools.jar \
          tlc2.TLC -tool -workers 1 -fp 0 -config Pick.cfg Pick.tla > out 2>&1 || rc=$?
        cat out
        # Exit 12 is TLC's "invariant violated"; statechart maps 11-13 to a
        # broken rule. It also shows that the name everystate-java selected the
        # Java stand-in: the plain everystate CLI rejects these Java arguments.
        [ "$rc" = 12 ]
        # The pinned engine ran, not another TLC.
        grep -qx 'TLC2 Version 2.19 of 08 August 2024 (everystate 0.4.3)' out
        # Message 2110 at level 1 with the line verdict.ts matches to name the broken invariant.
        grep -qx '@!@!@STARTMSG 2110:1 @!@!@' out
        grep -qx 'Invariant Zero is violated.' out
        # Two 2217 (TLC_STATE_PRINT2, level 4) trace states; trace.ts reads the
        # action from "<n>: <Action" and the state from the lines after it.
        [ "$(grep -cx '@!@!@STARTMSG 2217:4 @!@!@' out)" = 2 ]
        grep -qx '1: <Initial predicate>' out
        # TLC 1.7.4 form, which pstack's corpus matches: no (1) after the action.
        grep -qx '2: <Set line 4, col 11 to line 4, col 25 of module Pick>' out
        grep -qx 'x = 1' out
        touch $out
      '';
      # A state-dependent set filter over a product: TLC, tla-ts 0.0.10 and
      # everystate 0.4.3 find Inv violated, everystate 0.4.1 wrongly passes
      # ("No error has been found", exit 0; fixed upstream in 0.4.2, issue
      # #18). Proof: ~/.pi/artifacts/reviewer/everystate-swap-proof/T.tla.
      # Run as statechart runs $JAVA.
      everystate-filter = pkgs.runCommand "everystate-filter-check" { } ''
        printf '%s\n' '---- MODULE T ----' 'EXTENDS FiniteSets, Naturals' \
          'Keys == {"p", "q"} \X {"x", "y"}' 'VARIABLE on' \
          'Init == on = [k \in Keys |-> FALSE]' \
          "Next == \E k \in Keys : on' = [on EXCEPT ![k] = TRUE]" \
          'Open == {k \in Keys : on[k]}' \
          'Inv == Cardinality({k \in Open : k[1] = "p"}) <= 1' '====' > T.tla
        printf '%s\n' 'INIT Init' 'NEXT Next' 'INVARIANT Inv' 'CHECK_DEADLOCK FALSE' > T.cfg
        rc=0
        ${self.packages.${system}.everystate}/bin/everystate-java -cp /nonexistent/tla2tools.jar \
          tlc2.TLC -tool -workers 1 -fp 0 -config T.cfg T.tla > out 2>&1 || rc=$?
        cat out
        # Exit 12: TLC's "invariant violated", not 0 (the wrong pass).
        [ "$rc" = 12 ]
        # The broken invariant is named in the line verdict.ts reads.
        grep -qx 'Invariant Inv is violated.' out
        touch $out
      '';
      # A test file with a vi.mock of its unit, a fixed sleep and a retry gives
      # the three landmines rule names and exit 1; built-in Oxlint rules stay off.
      ts-gate = pkgs.runCommand "ts-gate-check" { } ''
        cd $TMPDIR
        printf '%s\n' 'import { test, vi } from "vitest";' 'vi.mock("./unit");' \
          'test("x", async () => { await new Promise((r) => setTimeout(r, 500)); }, { retry: 3 });' \
          'debugger;' > a.test.ts
        status=0
        ${pkgs.lib.getExe self.packages.${system}.ts-gate} --format=unix a.test.ts > out || status=$?
        cat out
        [ "$status" = 1 ]
        grep -q 'landmines(no-test-doubles)' out
        grep -q 'landmines(no-fixed-sleep)' out
        grep -q 'landmines(no-flake-masking)' out
        ! grep -q 'no-debugger' out
        touch $out
      '';
      # The pinned git-twig reports 0.6.0; `git twig new -b feat/x ../feat-x HEAD`
      # in a scratch repository with one commit creates a linked worktree on
      # branch feat/x at that commit with the same file bytes, and
      # `git twig list --porcelain` lists both worktrees. TWIG_TRACE=1 puts the
      # chosen backend (native clone or stock Git) in the log.
      git-twig = pkgs.runCommand "git-twig-check" { nativeBuildInputs = [ pkgs.git ]; } ''
        export PATH=${self.packages.${system}.git-twig}/bin:$PATH HOME=$TMPDIR/home
        export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
        mkdir $HOME
        git twig --version | tee version
        grep -qx 'git-twig 0.6.0' version
        cd $TMPDIR
        git init -q -b main repo
        cd repo
        # Text and binary bytes, so a checkout filter would show as a difference.
        printf 'line one\n\001\377 bytes\r\n' > tracked.txt
        git add tracked.txt
        git commit -q -m one
        rev=$(git rev-parse HEAD)
        TWIG_TRACE=1 git twig new -b feat/x ../feat-x HEAD > ../new.log 2>&1
        cat ../new.log
        # TWIG_TRACE took effect: the backend lines start with "git-twig: ".
        grep -q '^git-twig: ' ../new.log
        [ "$(git -C ../feat-x rev-parse HEAD)" = "$rev" ]
        [ "$(git -C ../feat-x symbolic-ref HEAD)" = refs/heads/feat/x ]
        cmp tracked.txt ../feat-x/tracked.txt
        # A linked worktree: .git is a file that points into the main repository.
        [ -f ../feat-x/.git ]
        [ -z "$(git -C ../feat-x status --porcelain)" ]
        git twig list --porcelain | tee ../list
        grep -qx "worktree $(pwd -P)" ../list
        grep -qx "worktree $(cd ../feat-x && pwd -P)" ../list
        grep -qx 'branch refs/heads/feat/x' ../list
        [ "$(grep -c '^worktree ' ../list)" = 2 ]
        touch $out
      '';
      # devenv-direnv with a stand-in devenv that writes the environment to
      # stdout and progress to stderr, as `devenv direnv-export` does.
      devenv-direnv = let
        standIn = pkgs.writeShellScriptBin "devenv" ''
          printf 'export LOADED=1\n'
          printf '%s\n' '• Evaluating shell' '  evaluating file /nix/store/x/default.nix' >&2
          if [ "$1" = broken ]; then echo 'error: attribute missing' >&2; exit 3; fi
        '';
      in pkgs.runCommand "devenv-direnv-check" { } ''
        run=${pkgs.lib.getExe (self.packages.${system}.devenv-direnv.override { devenv = standIn; })}
        fail=0
        expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fail=1; fi; }
        # A load from direnv that works: the environment on stdout, nothing on the screen.
        rc=0; _DEVENV_CALLER=direnv $run direnv-export > out 2> err || rc=$?
        expect "works: exit" "$rc" 0
        expect "works: environment" "$(cat out)" "export LOADED=1"
        expect "works: screen" "$(cat err)" ""
        # A load from direnv that fails: devenv's exit code and its log, without
        # the one line per evaluated file that buries the error.
        rc=0; _DEVENV_CALLER=direnv $run broken > out 2> err || rc=$?
        expect "fails: exit" "$rc" 3
        expect "fails: screen" "$(cat err)" "$(printf '%s\n' '• Evaluating shell' 'error: attribute missing')"
        # Any other caller (a person typing a devenv command through DEVENV_BIN): unchanged.
        rc=0; $run direnv-export > out 2> err || rc=$?
        expect "other caller: screen" "$(cat err)" "$(printf '%s\n' '• Evaluating shell' '  evaluating file /nix/store/x/default.nix')"
        [ $fail = 0 ] && touch $out
      '';
      # The pinned Lean reports 4.37.1, accepts a proof that holds, refuses a
      # claim that is false, and builds a program that runs (the lean-check
      # skill runs a Lean model as a program). Only lean and lake are in bin,
      # so the toolchain's own clang never comes before the system's on PATH.
      lean = pkgs.runCommand "lean-check" { } ''
        export PATH=${self.packages.${system}.lean}/bin:$PATH HOME=$TMPDIR/home
        mkdir $HOME
        fail=0
        expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fail=1; fi; }
        expect "names on PATH" "$(ls ${self.packages.${system}.lean}/bin | tr '\n' ' ')" "lake lean "
        lean --version | tee version
        expect "version" "$(grep -c 'version 4.37.1,' version)" 1
        expect "lake version" "$(lake --version | grep -c 'Lean version 4.37.1')" 1
        cd $TMPDIR
        printf '%s\n' 'theorem holds (n : Nat) : n + 0 = n := by simp' > Holds.lean
        rc=0; lean Holds.lean > holds.log 2>&1 || rc=$?
        cat holds.log
        expect "a proof that holds" "$rc" 0
        printf '%s\n' 'theorem wrong : (2 : Nat) + 2 = 5 := by decide' > Wrong.lean
        rc=0; lean Wrong.lean > wrong.log 2>&1 || rc=$?
        cat wrong.log
        expect "a false claim" "$rc" 1
        mkdir prog && cd prog
        printf '%s\n' 'name = "prog"' 'defaultTargets = ["prog"]' "" '[[lean_exe]]' 'name = "prog"' 'root = "Main"' > lakefile.toml
        printf '%s\n' 'def main : IO Unit := IO.println s!"sum {(List.range 5).foldl (· + ·) 0}"' > Main.lean
        rc=0; lake build > build.log 2>&1 || rc=$?
        tail -5 build.log
        expect "program builds" "$rc" 0
        expect "program runs" "$(.lake/build/bin/prog 2>&1)" "sum 10"
        [ $fail = 0 ] && touch $out
      '';
      # The Pele folder that STATECHART_PELE names holds package.json with
      # version 1.9.0 and dist/pele.js, and Node imports that file and finds
      # render, the function a chart page calls.
      pele = pkgs.runCommand "pele-check" { } ''
        dir=${self.packages.${system}.pele}
        fail=0
        expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fail=1; fi; }
        expect "package.json version" "$(${pkgs.nodejs}/bin/node -p "require('$dir/package.json').version")" "1.9.0"
        expect "dist/pele.js is a file" "$([ -f $dir/dist/pele.js ] && echo yes)" yes
        expect "node imports dist/pele.js" \
          "$(${pkgs.nodejs}/bin/node --input-type=module -e "const m = await import('$dir/dist/pele.js'); console.log(typeof m.render)")" \
          function
        [ $fail = 0 ] && touch $out
      '';
      # The build runs nixpkgs' install check plus an import of @effect/sql-sqlite-bun.
      ghui = self.packages.${system}.ghui;
      # Boots the built ghui in a pseudo-terminal with mock GitHub data
      # (GHUI_MOCK_PR_COUNT: no gh, no token, no network) until the app has
      # mounted and loaded its first pull request list (packages/ghui/start-check.py).
      # A bundle that fails at load, as "Migrator2 is not defined" did, fails it.
      ghui-start = pkgs.runCommand "ghui-start" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        mkdir $TMPDIR/home
        cd $TMPDIR
        HOME=$TMPDIR/home TERM=xterm-256color GHUI_MOCK_PR_COUNT=3 \
          GHUI_MOCK_WORKSPACE_PREFERENCES_PATH=off GHUI_DEBUG_LOG=$TMPDIR/debug.log \
          python3 ${./packages/ghui/start-check.py} \
          ${pkgs.lib.getExe self.packages.${system}.ghui} $TMPDIR/debug.log 30
        touch $out
      '';
      # Fails once nixpkgs' own ghui reaches the version packages/ghui pins, so
      # the override does not hold ghui back after a nixpkgs bump.
      ghui-override-needed =
        let g = self.packages.${system}.ghui;
        in pkgs.runCommand "ghui-override-needed" { } (
          if pkgs.lib.versionOlder g.nixpkgsVersion g.version then ''
            echo "ok   nixpkgs ghui ${g.nixpkgsVersion} < packages/ghui ${g.version}"
            touch $out
          '' else ''
            echo "OBSOLETE packages/ghui: nixpkgs ships ghui ${g.nixpkgsVersion}, packages/ghui pins ${g.version}."
            echo "Delete packages/ghui, use pkgs.ghui in modules/home.nix, and drop the ghui entries in flake.nix and expected-versions.nix."
            exit 1
          '');
      # Builds the package; the image digest and hash pin the core version, and
      # the build fails when version.yaml names another core version.
      supertokens = self.packages.${system}.supertokens;
      # A file over the limit is emptied in place (same inode) and gets one
      # marker line; a writer that holds an O_APPEND handle (as launchd's
      # StandardOutPath) keeps writing at the new end; a file at or under the
      # limit and a missing file stay untouched.
      # Against fake memory_pressure, sysctl and ps: one line with free %, swap
      # used and the 10 largest processes by RSS (base name, pid, MiB), in RSS
      # order; a log at the limit stays, a log over it moves to <log>.1 and a
      # new log starts; wrong arguments give usage and exit 64.
      memory-sampler = pkgs.runCommand "memory-sampler" { } ''
        run=${pkgs.lib.getExe self.packages.${system}.memory-sampler}
        mkdir $TMPDIR/bin
        printf '%s\n' '#!/bin/sh' \
          'echo "The system has 51539607552 (3145728 pages with a page size of 16384)."' \
          'echo "System-wide memory free percentage: 42%"' > $TMPDIR/bin/memory_pressure
        printf '%s\n' '#!/bin/sh' \
          'echo "total = 4096.00M  used = 2615.06M  free = 1480.94M  (encrypted)"' > $TMPDIR/bin/sysctl
        {
          echo '#!/bin/sh'
          echo 'cat <<EOF'
          echo '  2048   7 /usr/libexec/small'
          for i in 1 2 3 4 5 6 7 8 9 10; do echo "$((i * 10240)) $((100 + i)) /Applications/A B.app/p$i"; done
          echo 'EOF'
        } > $TMPDIR/bin/ps
        chmod +x $TMPDIR/bin/*
        export PATH=$TMPDIR/bin:$PATH
        log=$TMPDIR/m.log
        $run $log 1000000
        [ "$(wc -l < $log)" = 1 ]
        line=$(cat $log)
        grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{4} ' $log
        [ "''${line#* }" = 'free=42% swap_used=2615.06M top_rss=p10[110]=100M,p9[109]=90M,p8[108]=80M,p7[107]=70M,p6[106]=60M,p5[105]=50M,p4[104]=40M,p3[103]=30M,p2[102]=20M,p1[101]=10M' ]
        size=$(stat -c %s $log)
        $run $log $size
        [ "$(wc -l < $log)" = 2 ] && [ ! -e $log.1 ]
        $run $log $((size * 2 - 1))
        [ "$(wc -l < $log)" = 1 ] && [ "$(wc -l < $log.1)" = 2 ]
        if $run $log 2> $TMPDIR/err; then exit 1; else [ $? = 64 ]; fi
        grep -q usage $TMPDIR/err
        touch $out
      '';
      # A directory with a file and a relative symlink clones to an equal tree
      # (no output, exit 0) whose files are separate copies; an existing DST,
      # a missing SRC and a symlink SRC (also with trailing slashes) each fail
      # with one stderr line and leave no DST; wrong arguments give usage and
      # exit 64. EXDEV and
      # ENOTSUP need a second volume (hdiutil), so they are checked by hand.
      wt-clonefile = pkgs.runCommand "wt-clonefile" { } ''
        run=${pkgs.lib.getExe self.packages.${system}.wt-clonefile}
        cd $TMPDIR
        fails() { if "$run" "$@" 2> err; then echo "FAIL $* succeeded"; exit 1; fi; [ "$(wc -l < err)" = 1 ]; }
        mkdir -p src/sub && echo x > src/sub/f && ln -s sub/f src/link
        "$run" src dst > out 2>&1
        [ ! -s out ]
        diff -r --no-dereference src dst
        [ "$(readlink dst/link)" = sub/f ]
        echo y >> dst/sub/f
        [ "$(cat src/sub/f)" = x ]
        fails src dst
        grep -qF 'wt-clonefile: clonefile src -> dst: File exists' err
        fails none x
        grep -q 'No such file or directory' err && [ ! -e x ]
        ln -s src srclink
        # A trailing slash must not make lstat follow the top-level symlink.
        for s in srclink srclink/ srclink//; do
          fails "$s" y
          grep -q 'Not a directory' err && [ ! -e y ]
        done
        for args in "" "a b c"; do
          # shellcheck disable=SC2086
          if "$run" $args 2> err; then exit 1; else [ $? = 64 ]; fi
          grep -qx 'usage: wt-clonefile SRC DST' err
        done
        touch $out
      '';
      log-size-cap = pkgs.runCommand "log-size-cap" { } ''
        run=${pkgs.lib.getExe self.packages.${system}.log-size-cap}
        size() { stat -c %s "$1"; }
        head -c 2000 /dev/zero > $TMPDIR/big.log
        head -c 1000 /dev/zero > $TMPDIR/limit.log
        head -c 10 /dev/zero > $TMPDIR/small.log
        inode=$(stat -c %i $TMPDIR/big.log)
        exec 3>> $TMPDIR/big.log
        $run 1000 $TMPDIR/big.log $TMPDIR/limit.log $TMPDIR/small.log $TMPDIR/missing.log
        [ "$(stat -c %i $TMPDIR/big.log)" = "$inode" ]
        [ "$(wc -l < $TMPDIR/big.log)" = 1 ]
        grep -q "log-size-cap: truncated $TMPDIR/big.log at 2000 bytes (limit 1000)" $TMPDIR/big.log
        marker=$(size $TMPDIR/big.log)
        echo after >&3
        exec 3>&-
        [ "$(size $TMPDIR/big.log)" = $((marker + 6)) ]
        [ "$(tail -n 1 $TMPDIR/big.log)" = after ]
        [ "$(size $TMPDIR/limit.log)" = 1000 ] && [ "$(size $TMPDIR/small.log)" = 10 ]
        [ ! -e $TMPDIR/missing.log ]
        if $run 1000 2> $TMPDIR/err; then exit 1; fi
        grep -q usage $TMPDIR/err
        touch $out
      '';
      # Several templates in one run, against fake deadbolt and tmutil: each
      # target renders atomically with mode 0400, a failing template keeps its
      # last good file while the others render, deadbolt never gets the
      # caller's stdin (so it cannot prompt), a locked store is named in the
      # summary, and the log holds no value.
      secrets-render-multi = pkgs.runCommand "secrets-render-multi" {
        nativeBuildInputs = [ pkgs.bash pkgs.gnugrep pkgs.gnused pkgs.coreutils ];
        script = ./packages/secrets-render.sh;
      } ''
        mkdir -p $TMPDIR/bin
        # Fake `deadbolt run --env-file TEMPLATE -- COMMAND...`: exits 9 when
        # its stdin has data, 3 (locked) for a template that holds LOCKED, 1
        # for one that holds FAIL; else exports NAME=fake-value-NAME for each
        # reference and runs the command. Counts its calls.
        cat > $TMPDIR/bin/deadbolt <<'EOF'
        #!/usr/bin/env bash
        [ "$1 $2 $4" = "run --env-file --" ] || { echo "fake deadbolt: bad args $*" >&2; exit 2; }
        tpl=$3; shift 4
        echo "$tpl" >> "$TMPDIR/calls"
        if IFS= read -r _; then echo "fake deadbolt: stdin is not empty" >&2; exit 9; fi
        if grep -q LOCKED "$tpl"; then echo "error: store is locked" >&2; exit 3; fi
        if grep -q FAIL "$tpl"; then echo "fake failure" >&2; exit 1; fi
        while IFS= read -r line; do
          if [[ $line =~ ^([A-Za-z_][A-Za-z0-9_]*)=deadbolt:// ]]; then
            export "''${BASH_REMATCH[1]}=fake-value-''${BASH_REMATCH[1]}"
          fi
        done < "$tpl"
        exec "$@"
        EOF
        printf '#!/usr/bin/env bash\n[ "$1" = isexcluded ] && echo "[Excluded] $2"\nexit 0\n' > $TMPDIR/bin/tmutil
        # The script calls BSD stat (/usr/bin on the Mac) for the file time.
        printf '#!/usr/bin/env bash\necho 2026-10-24T00:00:00+0000\n' > $TMPDIR/bin/stat
        chmod +x $TMPDIR/bin/*
        patchShebangs $TMPDIR/bin
        export PATH=$TMPDIR/bin:$PATH RENDER_RETRY_SECONDS=0 RENDER_ATTEMPTS=2
        # stdin carries data: the script must give deadbolt /dev/null instead.
        echo leaked-stdin > $TMPDIR/stdin
        render() { bash -euo pipefail $script "$@" < $TMPDIR/stdin; }
        gnustat() { ${pkgs.coreutils}/bin/stat "$@"; }
        printf 'A=deadbolt://v/i/A\nB=deadbolt://v/i/B\n' > $TMPDIR/one.tpl
        # A plain (non-reference) line is copied and is not counted as a variable.
        printf '# comment\nPLAIN=dev\nC=deadbolt://v/j/C\n' > $TMPDIR/two.tpl
        s=$TMPDIR/state/secrets

        render $TMPDIR/one.tpl $s/one.env $TMPDIR/two.tpl $s/two.env > $TMPDIR/log
        grep -qx 'A="fake-value-A"' $s/one.env && grep -qx 'C="fake-value-C"' $s/two.env
        grep -qx 'PLAIN=dev' $s/two.env
        grep -q 'rendered 1 of 1 variables into .*/two.env' $TMPDIR/log
        [ "$(gnustat -c %a $s/one.env) $(gnustat -c %a $s/two.env) $(gnustat -c %a $s)" = "400 400 700" ]
        [ "$(wc -l < $TMPDIR/calls)" = 2 ]
        grep -q 'rendered 2 of 2 variables into .*/one.env' $TMPDIR/log
        [ "$(tail -n 1 $TMPDIR/log | cut -d' ' -f2-)" = "secrets-render: done: 2 of 2 files rendered" ]
        [ "$(ls -A $s)" = "$(printf 'one.env\ntwo.env')" ]  # no scratch folder left

        # The second template now fails: its last good file stays, the first renders.
        cp $s/two.env $TMPDIR/two.good
        echo 'FAIL=deadbolt://v/j/FAIL' >> $TMPDIR/two.tpl
        rm $TMPDIR/calls
        if render $TMPDIR/one.tpl $s/one.env $TMPDIR/two.tpl $s/two.env > $TMPDIR/log; then
          echo "FAIL a failed template must give a non-zero exit"; exit 1
        fi
        cmp $s/two.env $TMPDIR/two.good
        [ "$(wc -l < $TMPDIR/calls)" = 3 ]  # one.tpl once, two.tpl on both attempts
        grep -q 'failed for .*/two.env: deadbolt run exited 1: fake failure' $TMPDIR/log
        grep -q 'render failed for .*/two.env; last good file kept (1 variables, 2026-10-24T00:00:00+0000)' $TMPDIR/log
        [ "$(tail -n 1 $TMPDIR/log | cut -d' ' -f2-)" = "secrets-render: done: 1 of 2 files rendered" ]
        if grep -q fake-value $TMPDIR/log; then echo "FAIL the log holds a value"; exit 1; fi

        # A locked store: last good file kept, and the summary says how to recover.
        printf 'LOCKED=deadbolt://v/k/LOCKED\n' > $TMPDIR/locked.tpl
        cp $s/one.env $TMPDIR/locked.good
        cp $s/one.env $s/locked.env
        rm -f $TMPDIR/calls
        if render $TMPDIR/locked.tpl $s/locked.env > $TMPDIR/log; then
          echo "FAIL a locked store must give a non-zero exit"; exit 1
        fi
        cmp $s/locked.env $TMPDIR/locked.good
        [ "$(wc -l < $TMPDIR/calls)" = 1 ]  # locked: no retry
        grep -q 'failed for .*/locked.env: Deadbolt is locked' $TMPDIR/log
        tail -n 1 $TMPDIR/log | grep -q 'done: 0 of 1 files rendered; Deadbolt is locked: run deadbolt unlock, then secrets-refresh$'
        rm -f $s/locked.env

        # deadbolt missing from PATH: a clear error, last good file kept.
        mkdir $TMPDIR/nodb
        for t in bash dirname basename mktemp mkdir chmod mv rm grep date tmutil stat sleep; do
          ln -s "$(command -v $t)" $TMPDIR/nodb/$t
        done
        cp $s/one.env $TMPDIR/one.good
        if PATH=$TMPDIR/nodb render $TMPDIR/one.tpl $s/one.env > $TMPDIR/log; then
          echo "FAIL a missing deadbolt must give a non-zero exit"; exit 1
        fi
        cmp $s/one.env $TMPDIR/one.good
        grep -q 'failed for .*/one.env: deadbolt not found on PATH' $TMPDIR/log

        # A failed install (mv) is a failed render: non-zero exit, last good file kept.
        printf '#!/bin/sh\nexit 1\n' > $TMPDIR/bin/mv; chmod +x $TMPDIR/bin/mv; patchShebangs $TMPDIR/bin/mv
        if render $TMPDIR/one.tpl $s/one.env > $TMPDIR/log; then
          echo "FAIL a failed install must give a non-zero exit"; exit 1
        fi
        cmp $s/one.env $TMPDIR/one.good
        grep -q 'failed for .*/one.env: could not install the rendered file' $TMPDIR/log
        rm $TMPDIR/bin/mv

        # An odd argument count is a usage error.
        if render $TMPDIR/one.tpl 2> $TMPDIR/err; then exit 1; fi
        grep -q usage $TMPDIR/err
        touch $out
      '';
      # 9router start: env-file-exec waits for a late rendered env file, loads
      # it and runs the command; without the file it exits after the bound.
      env-file-exec-wait = pkgs.runCommand "env-file-exec-wait" { } ''
        run=${pkgs.lib.getExe self.packages.${system}.env-file-exec}
        f=$TMPDIR/9router.env
        ( sleep 2; printf 'SECRET="a$HOME\\"b"\n' > $f.tmp; mv $f.tmp $f ) &
        $run $f 30 /bin/sh -c 'printf %s "$SECRET" > '$TMPDIR'/got' > $TMPDIR/log
        wait
        [ "$(cat $TMPDIR/got)" = 'a$HOME"b' ]
        grep -q "waiting up to 30s for $f" $TMPDIR/log
        grep -q "loading $f (waited [1-9]s)" $TMPDIR/log

        # Missing file: exit 1 after the bound, with a clear log line, no start.
        if $run $TMPDIR/missing 2 /bin/sh -c 'touch '$TMPDIR'/started' > $TMPDIR/log; then exit 1; fi
        [ ! -e $TMPDIR/started ]
        grep -q "error: $TMPDIR/missing missing after 2s; not starting /bin/sh" $TMPDIR/log
        touch $out
      '';
      # Values written by secrets-render's env writer (its --write step, which
      # runs under `deadbolt run`) survive the zsh loader byte for byte ($,
      # backticks, quotes, backslashes, newlines, key pools). The expected
      # bytes come from the fixture values, not from the writer.
      shell-secrets-loader = pkgs.runCommand "shell-secrets-loader" {
        nativeBuildInputs = [ pkgs.bash pkgs.zsh pkgs.coreutils ];
        script = ./packages/secrets-render.sh;
        fixture = ./secrets/loader-fixture.bash;
        loader = builtins.replaceStrings [ "@shellEnvFile@" ] [ "$RENDERED" ]
          (builtins.readFile ./secrets/load-shell-secrets.zsh);
      } ''
        export HOME=$TMPDIR
        export RENDERED=$TMPDIR/shell.env
        bash $fixture $TMPDIR/shell.env.tpl $TMPDIR/expected $TMPDIR/values
        ( set -a; source $TMPDIR/values; bash $script --write $TMPDIR/shell.env.tpl $RENDERED )
        grep -qx '# comment line stays literal' $RENDERED
        printf '%s\n' "$loader" > $TMPDIR/loader.zsh
        zsh -f -c '
          source $TMPDIR/loader.zsh
          while read -r name hex; do
            got=$(printf "%s" "''${(P)name}" | od -An -tx1 | tr -d " \n")
            if [[ $got == $hex ]]; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
          done < $TMPDIR/expected
          exit ''${fail:-0}
        '
        # A name that is already set keeps its value.
        PLAIN=preset zsh -f -c 'source $TMPDIR/loader.zsh && [[ $PLAIN == preset && -n $POOL ]]'
        # With xtrace on, the trace holds no value, and the values still load.
        zsh -f -c 'setopt xtrace; source $TMPDIR/loader.zsh; unsetopt xtrace; [[ $PLAIN == abc123XYZ ]]' 2> $TMPDIR/trace
        if grep -qF abc123XYZ $TMPDIR/trace; then echo "FAIL xtrace leaks a value"; exit 1; fi
        # Without a rendered file the loader exports nothing and succeeds.
        RENDERED=$TMPDIR/missing zsh -f -c 'source $TMPDIR/loader.zsh && [[ -z ''${PLAIN-} ]]'
        touch $out
      '';
    };

    # A host with a placeholder user ("example") built from the shared
    # modules only, so a broken shared module fails here and not first in a
    # host repository (ADR 0005).
    darwinConfigurations.example = nix-darwin.lib.darwinSystem {
      modules = [
        self.darwinModules.common
        {
          system.primaryUser = "example";
          users.users.example.home = "/Users/example";
          nixpkgs.overlays = [ self.overlays.default ];
        }
        home-manager.darwinModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          # With the opt-in storage sweeps, so their plists are built too.
          home-manager.users.example = self.lib.homeModule { extraImports = [ self.homeModules.storageSweeps ]; };
        }
      ];
    };
  };
}
