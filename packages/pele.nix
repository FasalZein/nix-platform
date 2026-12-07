# Pele 1.9.0, the Mermaid renderer that pstack's statechart skill uses to draw
# its chart page. The skill reads STATECHART_PELE (set in modules/darwin.nix)
# as the folder of the unpacked package, the one that holds dist/pele.js and
# package.json, and installs nothing (owner decision 2026-12-07: "a check
# downloads nothing", so no npm install on the first chart).
#
# Source: the published npm tarball by exact version and registry hash, so no
# package manager runs. On 2026-12-07 the hash below was the registry's own
# dist.integrity for pele@1.9.0, and the downloaded tarball hashed to the same
# sha512 (openssl dgst -sha512) and to the registry's dist.shasum
# 461843cec42c4fa053c595bc3c632b592a1cb032 (shasum -a 1).
#
# Dependencies: none. On 2026-12-07 neither the registry entry nor the
# tarball's package.json listed dependencies, peer, optional or bundled
# dependencies, and it has no install scripts. Plain JavaScript, no native
# code, so one package serves every platform.
#
# Age: published 2026-10-22T22:45Z (registry "time"), older than the 7 days
# this Mac asks for. Newer releases exist (1.13.0 on 2026-12-07); the skill
# pins 1.9.0.
#
# Layout: $out is the package folder itself, unchanged: $out/package.json,
# $out/dist/pele.js and the rest of the tarball.
# Checked by flake check pele: the version, dist/pele.js, and a Node import.
{ lib, stdenvNoCC, fetchurl }:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "pele";
  # Exact pin, no range. See the header.
  version = "1.9.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/pele/-/pele-${finalAttrs.version}.tgz";
    # npm registry "integrity" field.
    hash = "sha512-KUmBt7P5JduVKQaP6FKfXiRgH3LBVIKsmdgPJZU7jD3ye6F+Z8fbms+OjivE7rWY09Qx+5X65VKe/9ywKFJ9Sw==";
  };

  sourceRoot = "package";

  dontConfigure = true;
  dontBuild = true;
  # Published files stay as they are.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -R . $out/
    runHook postInstall
  '';

  meta = {
    description = "Pele 1.9.0, a Mermaid renderer to SVG, unpacked for pstack's statechart skill";
    homepage = "https://pele.run";
    license = lib.licenses.mit;
    platforms = lib.platforms.all;
  };
})
