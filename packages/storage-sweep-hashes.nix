# The approved content of the storage sweeps in ~/.pi/agent (sha256 of each
# file). storage-sweep runs a sweep only when its copy matches, so what runs
# at 04:00 changes only when the owner changes this file and rebuilds.
# Source: ~/.pi/agent branch storage-sweeps, commit 89764a2 (2026-12-17).
{
  "trash-expire" = "cce22cc1ea41d54a204fbef5c2b6453a99ca9cc5e2af9c9247e7a69b4e5b9ad1";
  "tmp-sweep" = "d7e5f9a65f9ad2870c1511d84f5f119f554d01a114bbf103bd6709443781cdbc";
  "artifacts-sweep" = "722133863640dd75f359030fa9ca0614fc1c936ddb9b20afcf8449e81ff4a0cd";
  "lib/sweep.sh" = "ebf5f035a0728f0e595f40324e76c7d101d4aa7b035e44f76dffb46d0cfdc0fe";
}
