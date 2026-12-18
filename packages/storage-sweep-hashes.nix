# The approved content of the storage sweeps in ~/.pi/agent (sha256 of each
# file). storage-sweep runs a sweep only when its copy matches, so what runs
# at 04:00 changes only when the owner changes this file and rebuilds.
# Source: ~/.pi/agent branch scratch-jobs-55a9a8ec, commit 4af40c6
# (2026-12-18, after review): lib/sweep.sh with the mount-point guard and
# the -execdir permission repair; artifacts-archive reworked; tmp-sweep and
# scratch-sweep keep an entry with a mount inside. trash-expire unchanged
# since commit 6515f51 (2026-12-17). launchd runs only tmp-sweep and
# scratch-sweep from this list; trash-expire and artifacts-archive run from
# pi (owner 2026-12-18), artifacts-sweep by hand.
{
  "trash-expire" = "cce22cc1ea41d54a204fbef5c2b6453a99ca9cc5e2af9c9247e7a69b4e5b9ad1";
  "tmp-sweep" = "e2e3986caa1316d116520aed9933d8ed7da7f30c48126c150bb12b33b0c5fcd1";
  "artifacts-sweep" = "efe6d3aeb2079caebb840b22e839ebc2d472dc3ae95a3f4529c5fadd11ae17d6";
  "scratch-sweep" = "e8eb001f1d85d4af9d9520bd43c17b50bd0f5d3a5731d0d2dfd0a9e625380532";
  "artifacts-archive" = "de784e2d93111e13b298bf7f31cc85235a2e6710779fc70984c38f90eb15a55e";
  "lib/sweep.sh" = "4cb4ff5e1d7e95ee02818d404c2665af2879e65858a6622608e0b58dd2bbebc3";
}
