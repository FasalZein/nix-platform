# The approved content of the storage sweeps in ~/.pi/agent (sha256 of each
# file). storage-sweep runs a sweep only when its copy matches, so what runs
# at 04:00 changes only when the owner changes this file and rebuilds.
# Source: ~/.pi/agent branch storage-sweeps, commit 6515f51 (2026-12-17);
# tmp-sweep from branch tmp-sweep-alarm-d332087a, commit 7e863cf (2026-12-18).
{
  "trash-expire" = "cce22cc1ea41d54a204fbef5c2b6453a99ca9cc5e2af9c9247e7a69b4e5b9ad1";
  "tmp-sweep" = "aaff67b2f6d56be8f26880e720ab83f8eadbe7eeae9bb60b024d4934fd97547c";
  "artifacts-sweep" = "91f4197c5f3630fd7e63cfecfd9511e43a243f431896346f0b5389c5681b2a84";
  "lib/sweep.sh" = "ebf5f035a0728f0e595f40324e76c7d101d4aa7b035e44f76dffb46d0cfdc0fe";
}
