# The approved content of the storage sweeps in ~/.pi/agent (sha256 of each
# file). storage-sweep runs a sweep only when its copy matches, so what runs
# at 04:00 changes only when the owner changes this file and rebuilds.
# Source: ~/.pi/agent branch storage-sweeps, commit cb5753b (2026-12-17).
{
  "trash-expire" = "cce22cc1ea41d54a204fbef5c2b6453a99ca9cc5e2af9c9247e7a69b4e5b9ad1";
  "tmp-sweep" = "844aaa69593224238561bf6a55c12174b779538004ba9309a74bda8da922326b";
  "artifacts-sweep" = "963b8045da53c4956f84f0979308416121da05fd92405f538cf304d3c975e292";
  "lib/sweep.sh" = "81e6bcd974dc38c3e8b28164250763f42ebc571c3289c2c999e9fa72290ade99";
}
