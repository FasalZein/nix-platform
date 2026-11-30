# everystate, a TLA+ model checker in Rust that reproduces TLC's output, as
# the one TLA+ engine of this Mac and the TLC engine of pstack's statechart
# skill. It replaces tla-ts (owner decision 2026-11-30). From the published
# npm tarball by exact version and registry hash, so a check downloads
# nothing, no package manager runs, and the host's 7-day minimum release age
# (~/.bunfig.toml minimumReleaseAge) is neither read nor changed: 0.4.1 was
# published 2026-11-19, more than 7 days before this pin (2026-11-30).
# The tarball ships prebuilt native binaries under native/<platform>-<arch>/;
# the darwin ones link only /usr/lib/libSystem.B.dylib and the linux ones are
# static, so no Node runs (bin/everystate.mjs, the npm launcher, only picks
# that binary).
# The binary is the Java stand-in (`java -cp tla2tools.jar tlc2.TLC ...`)
# when the last component of argv[0] starts with `everystate-java` or is
# `java`, or when its first argument is `java`. It reads argv[0], not the
# resolved file, so a symlink is enough (checked on 0.4.1: a symlink named
# everystate-java exits 12 with TLC's trace on a violated invariant).
# statechart spawns $JAVA as one executable without a shell; Node passes the
# command path as argv[0].
# Evidence: on 2026-11-30, the Nix-built everystate-java gave the reports and
# charts that upstream recorded from Java TLC on all 33 cases of pstack's
# statechart corpus (~/.pi/artifacts/worker/everystate-engine/corpus.txt).
# everystate is v0.x: re-run that corpus on every version bump.
{ lib, stdenvNoCC, fetchurl }:

let
  # Nix system to the npm package's native/<platform>-<arch> directory.
  natives = {
    aarch64-darwin = "darwin-arm64";
    x86_64-darwin = "darwin-x64";
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x64";
  };
  system = stdenvNoCC.hostPlatform.system;
  native = natives.${system} or (throw "everystate: no prebuilt binary for ${system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "everystate";
  # Exact pin, no range. Not 0.4.2 or 0.4.3: published 2026-11-29 and
  # 2026-11-30, inside the 7-day window.
  version = "0.4.1";

  src = fetchurl {
    url = "https://registry.npmjs.org/everystate/-/everystate-${finalAttrs.version}.tgz";
    # npm registry "integrity" field.
    hash = "sha512-edqnujHaz9iTzuFskCa3IiU2evgh/dMnwkQofnW9rZ3tr7VYN7LGzHOxszPKD0MSr+VK1ssKDe4csHRNy8q64w==";
  };

  dontConfigure = true;
  dontBuild = true;
  # Prebuilt, signed binary: stripping or patching would break the signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 native/${native}/everystate $out/bin/everystate
    # The Java stand-in for statechart's $JAVA (see the header).
    ln -s everystate $out/bin/everystate-java
    runHook postInstall
  '';

  meta = {
    description = "TLA+ model checker with TLC-compatible output, and a Java stand-in for pstack statechart";
    homepage = "https://github.com/mattzcarey/everystate";
    license = lib.licenses.mit;
    mainProgram = "everystate";
    platforms = builtins.attrNames natives;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
