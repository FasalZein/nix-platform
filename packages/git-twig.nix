# git-twig 0.6.0, the `git twig` subcommand: `git twig new` creates ordinary
# linked Git worktrees whose files are native copy-on-write clones on APFS
# (stock Git checkout elsewhere). Rust, MIT, https://github.com/leostera/git-twig.
# Git finds it as `git twig` because the executable is named git-twig on PATH;
# it calls the git on PATH (upstream asks for Git 2.40 or later).
#
# Source: the GitHub release archive for this platform (prebuilt binary,
# git-twig.1 man page, LICENSE), fetched by exact version and hash, so a check
# downloads nothing and no package manager or compiler runs. Chosen over the
# npm tarball (all five platforms' binaries in one 4.9 MB file, plus a Node
# launcher this package would not use) and over a source build (nixpkgs' Rust
# 1.99 is new enough, but it needs a cargoHash and a full compile for the same
# binary). The darwin-arm64 binary in the release archive is byte-identical to
# binaries/darwin-arm64/git-twig in the npm tarball git-twig-0.6.0.tgz (cmp).
#
# Hashes: the release's SHA256SUMS file, verbatim. On 2026-12-01 each value
# matched the asset digest that the GitHub releases API reports and the sha256
# in the release's Homebrew formula (git-twig.rb); the aarch64-darwin archive
# was downloaded and its shasum -a 256 matched. The other platforms' archives
# were not downloaded or built here.
# The darwin binary links only /usr/lib/libSystem.B.dylib and
# /usr/lib/libiconv.2.dylib (otool -L) and carries an ad-hoc linker signature.
#
# Age: the release assets were uploaded 2026-11-24T20:52Z and the npm package
# was published 2026-11-24T21:01:14Z. This Mac installs no release younger
# than 7 days, which for this release ends 2026-12-01T21:01:14Z. Owner
# decision 2026-12-01: an exception for git-twig 0.6.0, installed some hours
# before that time. Before the install the binary ran only in the flake check
# git-twig (a Nix build).
# Checked by flake check git-twig: --version, `git twig new -b` in a scratch
# repository (HEAD and file bytes), `git twig list --porcelain`, with
# TWIG_TRACE=1 so the log names the backend.
{ lib, stdenvNoCC, fetchurl }:

let
  # Nix system to the release's target triple and its SHA256SUMS line.
  targets = {
    aarch64-darwin = { triple = "aarch64-apple-darwin"; sha256 = "3bc6ea5e9d5c2b3ec1f414e043c54f64bada292dfd1a1ada271375496803637e"; };
    x86_64-darwin = { triple = "x86_64-apple-darwin"; sha256 = "ae53b6610b6f712354ddd39b03a292cf7a966e22975453451bb5e03a34fd4743"; };
    aarch64-linux = { triple = "aarch64-unknown-linux-gnu"; sha256 = "dd4a6f83755d6cdd1027c21a2dc1e70ac643e114af751523c63252d57dfa9cec"; };
    x86_64-linux = { triple = "x86_64-unknown-linux-gnu"; sha256 = "c9fb6aaac9b3e8b33afcd185f0cdf1c0803ab724f716c82c4f7a1925029b8965"; };
  };
  system = stdenvNoCC.hostPlatform.system;
  target = targets.${system} or (throw "git-twig: no release archive for ${system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "git-twig";
  # Exact pin, no range. See the header for the 7-day age.
  version = "0.6.0";

  src = fetchurl {
    url = "https://github.com/leostera/git-twig/releases/download/v${finalAttrs.version}/git-twig-v${finalAttrs.version}-${target.triple}.tar.gz";
    inherit (target) sha256;
  };

  # The archive has no top-level directory.
  sourceRoot = ".";

  dontConfigure = true;
  dontBuild = true;
  # Prebuilt, signed binary: stripping or patching would break the signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 git-twig $out/bin/git-twig
    install -Dm644 git-twig.1 $out/share/man/man1/git-twig.1
    runHook postInstall
  '';

  meta = {
    description = "Linked Git worktrees with native copy-on-write (git twig)";
    homepage = "https://github.com/leostera/git-twig";
    license = lib.licenses.mit;
    mainProgram = "git-twig";
    platforms = builtins.attrNames targets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
