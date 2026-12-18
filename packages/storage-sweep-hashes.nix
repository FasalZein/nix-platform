# The approved content of the storage sweeps in ~/.pi/agent (sha256 of each
# file). storage-sweep runs a sweep only when its copy matches, so what runs
# at 04:00 changes only when the owner changes this file and rebuilds.
# Source: ~/.pi/agent branch scratch-jobs-55a9a8ec, commit 0dc7f46
# (2026-12-18): scratch-sweep and artifacts-archive new; lib/sweep.sh with the
# shared keep list, task selection and process snapshot and the permission
# repair before rm; tmp-sweep and artifacts-sweep moved onto those functions;
# trash-expire unchanged since commit 6515f51 (2026-12-17).
{
  "trash-expire" = "cce22cc1ea41d54a204fbef5c2b6453a99ca9cc5e2af9c9247e7a69b4e5b9ad1";
  "tmp-sweep" = "5da7935dcaecef3e14e5d7fed9b6f6ab72188fee8b48c9d8497ae933d0ba3216";
  "artifacts-sweep" = "b59603fed76faf996be844e9ddc6647fa374d711c720e19fdd1c9638d35d9d72";
  "scratch-sweep" = "2bc6963d14406321782700c7ee9261f1e1f41615d1d1d87b5faaabff0e1e5284";
  "artifacts-archive" = "659a74200b408ecd917ed1fc2c0a0f9c32778b6a766d40b899cdbe2ca9a4781f";
  "lib/sweep.sh" = "42fd86397c8e9860bc30c336204aeab40c04b4bcaa7b2b53e23fd6be032b981a";
}
