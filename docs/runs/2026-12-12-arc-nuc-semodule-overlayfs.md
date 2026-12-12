# 2026-12-12 — ARC nuc build: libsemanage EXDEV on overlayfs (mechanism, evidence, fix)

Harness: `arc-kinoite` scale set (nuc-hosted ARC), runner image
`ghcr.io/faulty-technology/arc-build-runner:2.339.0-b2`, spike workflow
`.github/workflows/arc-spike.yaml` on branch `arc-probe`. Companion to
`2026-12-12-arc-kinoite-probe.md` (registration/attestation proof).

## Failure

`kinoite-nuc` builds fail deterministically (~100 s in) on ARC pods while the
same Containerfile builds green on GitHub-hosted. Failing chain (from the
diagnostic re-run capture, run 49032867154):

1. `k3s-selinux` %post scriptlet: libsemanage
   `rename(/etc/selinux/targeted/active → previous)` fails with
   **EXDEV ("Invalid cross-device link")** → falls back to non-atomic
   `semanage_copy_dir_flags()`.
2. The fallback leaves the sandbox inconsistent (under nested overlay).
3. Explicit `semodule -i k3s_device_plugin.cil`
   (`build_files/profiles/nuc/k3s.sh`): `rename(tmp → active)` hits
   **ENOTEMPTY** → `semodule: Failed!` → build exit 1.

kinoite/kinoite-north never run `k3s.sh`, hence nuc-only.

## Mechanism (known upstream class)

Overlayfs does not support renaming a directory whose source and destination
resolve across layers. libsemanage's copy fallback exists for exactly this
(upstream: SELinuxProject/selinux#343, RHBZ 2068085, spinics selinux
msg39392). Under **nested overlay** (buildah's overlay inside the pod's
containerd-overlayfs rootfs) the fallback produces a corrupted store state;
on a regular filesystem it produces a consistent one. Cross-reference:
tuna-os/tunaOS#1725 documents the identical chain for NVIDIA overlay builds
and ships a bats-tested copy-up fix (commit 507f510e + refinement 8686a192).

## Evidence matrix (spike runs)

| Run | Test | Result |
|---|---|---|
| 49030597087 / 49032867154 | full 3-image spike on b2 | kinoite+north SUCCESS end-to-end; nuc fails at semodule (2×) |
| 49034862896 | (infra) first probe attempt | workflow rejected at parse time — job-level `if` cannot use the `matrix` context; 0 jobs, no data |
| 49034995466 | A1 synthesized mini-probe (mv + bare CIL, 3 storage variants) | invalid as evidence: fresh container doesn't reproduce the mid-build EXDEV state; bare CIL lacks the package types (`SEMODULE-EXIT=1` everywhere) |
| 49035553794 | A2 real nuc build per storage variant | died on inherited `bash -e` before verdicts (fixed); fingerprint captured: **default = rootless kernel overlay**, no fuse helper |
| 49035741641 | A3 default vs forced-fuse, real builds | identical failure (`exdev=2 semodule_failed=2` both); fuse-engagement label unverified |
| 49036085857 | A4 rootful (`sudo buildah`, passwordless sudo in image) | identical failure → userns/fuse exonerated |
| 49036723526 | A5 mkdirprev + copyup (python apply) | mkdirprev dead: EXDEV hits the *source* `active`; copyup never ran (apply FAILED, traceback in Forbidden log channel) |
| 49036957530 | A6 copyup (awk+heredoc insertion, validated locally) | dead: EXDEV warning persists (rc=126); overlay copy-up/redirect state survives the mv round trip |
| 49037362112 | **A7 emptyDir-backed store, plain nuc build** | **rc=0, `Checks passed: 14`, `semodule_failed=0`** (EXDEV warning still fires once — inherent — but the fallback state is consistent, so `semodule -i` succeeds) |

Fingerprint (A7): store on `/dev/nvme0n1p3 ... type xfs` (emptyDir, raw XFS),
not overlay. A5/A6 also killed: storage-driver knobs (A3/A4), vfs (subuid
gid-998 gap: image layers carry gid 998, outside `100000-65536`), rootful
(A4).

## Fix (shipped, in-scope)

Homelab `clusters/nuc/infrastructure/arc/helmrelease-arc-kinoite.yaml`
(HelmRelease v3): emptyDir `containers-storage` (sizeLimit 25Gi) mounted at
`/home/runner/.local/share/containers` + pod `fsGroup: 1001`. Layers move off
the nested overlay onto the node's raw XFS. Single-commit revertable.

Alternative not taken: porting tunaOS's copy-up block into `k3s.sh` (theirs
copies the whole `targeted/` dir with `cp -a`, clears `tmp`/`previous` first,
then `semodule`; tested against real overlayfs). That is a kinoite-repo change
— pending user decision. emptyDir and copy-up are not mutually exclusive.

## Sizing data (openspec task 3.1)

- Per-pod storage peaks (run 49032867154, 3-concurrent): kinoite 8.17 GiB,
  north 11.96 GiB; node `df_used` +~20 GiB total, ≥355 GiB free throughout.
- Memory: live `kubectl top` during flip run 49036497239: 2.1 / 1.8 GiB per
  ARC pod vs the 6Gi limit; node MemAvailable floor 52.6 GiB; zero
  OOM/evictions across every spike/probe/flip run.
- CPU: pods observed at 0.5–1.0 cores vs the 8-core limit.
- Verdict: 60Gi ephemeral / 6Gi memory / 8 CPU bounds hold with headroom;
  emptyDir sizeLimit 25Gi caps the store (peak measured 11.96 GiB).

## Flip status

Full migration landed 2026-12-12 (kinoite main): all three images build on
`arc-kinoite`. The staged step (kinoite + north, commit `c44909d`) was
production-verified by run 49036497239 — all legs + cleanup SUCCESS, first
production images built on the nuc (dep-graph/SARIF/cosign/attest green
on-pod).

First all-ARC production run `49041044950` (attempt 1): **kinoite-nuc
SUCCESS** — the emptyDir fix works in production for the image it was made
for. But **kinoite and kinoite-north FAILED** at Build Image with
`'overlay' is not supported over overlayfs, a mount_program is required:
backing file system is unsupported for this graph driver` — buildah
evaluated an overlayfs-backed store root in those two pods, even though the
emptyDir (raw XFS, v7 fingerprint) was in the template that nuc's pod
demonstrably used in the same run. Mechanism unresolved: per-pod mount
variance vs action-specific store-path resolution are both open — note the
previous run passed the same action on an overlay-backed pod rootfs with no
mount_program, which complicates both explanations. Attempt 2 (rerun of the
failed legs) in flight at time of writing. If attempt 2 fails identically:
next evidence is an in-job fingerprint from the failing pod shape (mount/df
of the store path, `buildah info` GraphDriverName/Root, HOME/XDG env) before
any further change; fallback is reverting the emptyDir and porting the
tunaOS copy-up fix into `k3s.sh` (kinoite-repo change, pending user
decision).

`Maximize build space` is gated off for all three legs
(`maximize_space: false`).

## Cleanup debt (user action)

- `ghcr.io/faulty-technology/kinoite-nuc`: versions `1754620227`
  (`arc-probe-smoke`) and `1754616629` (untagged orphan) — probe push smokes.
- `kinoite` / `kinoite-north` packages: `arc-spike-<run_id>` (+ `.sig`) tags
  from spike runs 49030597087 / 49032867154 (the nightly cleanup job keeps 30
  versions; these age out or can be deleted manually).

## Process note

The upstream-class search happened late (after five probe runs; user prompt).
One search at the second identical failure would have surfaced the mechanism,
the tested copy-up alternative, and the redirect_dir nuance earlier. Tripwire
gap noted: "same failing behaviour" tripwires read as coding-loop-shaped;
CI/infra failure signatures warrant the same treatment.