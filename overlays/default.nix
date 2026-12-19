# Pins for tools that package.json and lockfiles do not pin.
# Rust is not here: each repo pins it in rust-toolchain.toml (devenv languages.rust.toolchainFile).
# pnpm is not here: repos pin it in package.json "packageManager"; corepack enforces it.
# Worker caps (VITEST_MAX_WORKERS, CARGO_BUILD_JOBS) are not here: modules/darwin.nix sets them in environment.variables.
# Expected versions: ../expected-versions.nix (checked by `nix flake check`).
final: prev: {
  # Bun 1.5.0 for every project on the host (owner, 2026-12-18); the locked nixpkgs ships 1.4.4. Same derivation, other release zips.
  # Hashes: SHASUMS256.txt of the release, clearsigned by Robobun <robobun@oven.sh> (key F3DCC08A8572C0749B3E18888EAB4D40A7B22B59).
  bun = prev.bun.overrideAttrs (old: {
    version = "1.5.0";
    # src follows passthru.sources below, so the version and src do change together.
    __intentionallyOverridingVersion = true;
    passthru = old.passthru // {
      sources = {
        aarch64-darwin = final.fetchurl {
          url = "https://github.com/oven-sh/bun/releases/download/bun-v1.5.0/bun-darwin-aarch64.zip";
          hash = "sha256-8ZTCyXwYzzseVbW+hrzG8x2PthThltomaYbfRAJ+bmc=";
        };
        aarch64-linux = final.fetchurl {
          url = "https://github.com/oven-sh/bun/releases/download/bun-v1.5.0/bun-linux-aarch64.zip";
          hash = "sha256-JPAjC8twdHz0iSAZeiK6TgV9Z2NjgaOnZLanf3Bi8Vk=";
        };
        x86_64-linux = final.fetchurl {
          url = "https://github.com/oven-sh/bun/releases/download/bun-v1.5.0/bun-linux-x64-baseline.zip";
          hash = "sha256-leV+7L4V1FcLA1O60Onu4zZWyKTlM67oZ3ga2+LacB0=";
        };
      };
    };
  });

  # Node majors: repos pick one with languages.javascript.package = pkgs.nodejs_22 or pkgs.nodejs_24.
  # nodejs_22 and nodejs_24 come from nixpkgs (flake.lock).

  # Major versions are chosen here; the exact version comes from flake.lock (nixpkgs).
  nodejs = final.nodejs_24;
  postgresql = final.postgresql_17;
  # uv: the nixpkgs version from flake.lock, checked against expected-versions.nix.
}
