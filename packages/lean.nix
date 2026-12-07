# Lean 4.36.0: `lean` and `lake` for the Lean mode of the statechart skill and
# for the lean-check skill. Exact version on purpose: statechart accepts only
# v4.36.0 (its lean/toolchain.ts), and nixpkgs ships lean4 4.35.0.
#
# Source: the official release archive for this platform (prebuilt, signed
# toolchain with its own clang, linker and libraries), fetched by exact version
# and hash, so nothing is compiled. The aarch64-darwin hash is the one the
# statechart skill pins for this archive; on 2026-12-07 it matched the asset
# digest that the GitHub releases API reports, and the archive was downloaded
# and its shasum -a 256 matched. Other platforms are not packaged here.
#
# Age: released 2026-11-16, older than the 7 days this Mac asks for.
#
# Layout: the toolchain is in $out/toolchain, unchanged. $out/bin holds only
# `lean` and `lake`, as launchers, so the toolchain's own clang, ld64.lld and
# llvm-ar never come before the system's on PATH. LEAN_SYSROOT=$out/toolchain
# also works.
# Checked by flake check lean: the version, a proof that holds, a claim that
# is false, a built and run program, and the two names in $out/bin.
{ lib, stdenvNoCC, fetchurl, unzip }:

let
  targets = {
    aarch64-darwin = { file = "darwin_aarch64"; sha256 = "35ea8a8eba3d014feb16414610454322f6aad7679f8f0d9f09fb63754bb16e39"; };
  };
  system = stdenvNoCC.hostPlatform.system;
  target = targets.${system} or (throw "lean: no release archive packaged for ${system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "lean";
  # Exact pin, no range. See the header.
  version = "4.36.0";

  src = fetchurl {
    url = "https://github.com/leanprover/lean4/releases/download/v${finalAttrs.version}/lean-${finalAttrs.version}-${target.file}.zip";
    inherit (target) sha256;
  };

  nativeBuildInputs = [ unzip ];
  sourceRoot = "lean-${finalAttrs.version}-${target.file}";

  dontConfigure = true;
  dontBuild = true;
  # Prebuilt, signed binaries: stripping or patching would break the signatures.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/toolchain $out/bin
    cp -R . $out/toolchain/
    # Launchers, not links: each tool finds its libraries from its own real path.
    for tool in lean lake; do
      printf '#!/bin/sh\nexec %s "$@"\n' "$out/toolchain/bin/$tool" > $out/bin/$tool
      chmod 755 $out/bin/$tool
    done
    runHook postInstall
  '';

  meta = {
    description = "Lean 4.36.0 theorem prover and its build tool lake";
    homepage = "https://lean-lang.org";
    license = lib.licenses.asl20;
    mainProgram = "lean";
    platforms = builtins.attrNames targets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
