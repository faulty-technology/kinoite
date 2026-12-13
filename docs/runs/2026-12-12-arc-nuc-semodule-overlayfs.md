---
type: Run
---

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
containerd-overlayfs rootfs) the fallback trips over the stale `tmp`/`previous`
directories its own failed commit leaves behind (ENOTEMPTY) and the sandbox
ends inconsistent; nuc-verify 49044440392 refined this — with that debris
cleared, even on nested overlay the fallback produces *consistent* state
(EXDEV still fires; `semodule -i` succeeds). Cross-reference:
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
| 49044440392 | **nuc-verify: copy-up block on the reverted (bare) template** | **rc=0, `Checks passed: 14`, `semodule -l` reached** (k3s_device_plugin present); `exdev=2` — the renames are *not* intra-layer after the copy-up; the debris-clearing is what makes the fallback consistent. `semodule_failed=1` = the %post scriptlet's tolerated internal noise (it never killed a build) |

Fingerprint (A7): store on `/dev/nvme0n1p3 ... type xfs` (emptyDir, raw XFS),
not overlay. A5/A6 also killed: storage-driver knobs (A3/A4), vfs (subuid
gid-998 gap: image layers carry gid 998, outside `100000-65536`), rootful
(A4).

## Fix

### Attempted and reverted: emptyDir-backed buildah store

Homelab `clusters/nuc/infrastructure/arc/helmrelease-arc-kinoite.yaml`
(HelmRelease v3) mounted an emptyDir (sizeLimit 25Gi, pod `fsGroup: 1001`) at
the rootless buildah store path, moving layers off nested overlay onto raw
XFS. It worked — nuc built green twice under it (A7 probe 49037362112;
production run 49041044950 attempt 1 — the rerun --failed attempt 2 replayed that success without rebuilding nuc) — but attempt 1 also failed 2
of 3 pods (kinoite, kinoite-north) at Build Image with `'overlay' is not
supported over overlayfs, a mount_program is required`: buildah evaluated an
overlayfs-backed store root despite the mount being in the template nuc's
pod demonstrably used in the same run. Attempt 2 (identical template, fresh
pods) went 3/3 green — per-pod variance, mechanism never identified (failing
pods are gone; no fingerprints obtainable after the fact). A ~29%
unexplained per-pod failure rate is not a state to leave production builds
in. Reverted in homelab `1930456` (HelmRelease v4): ARS back to the bare
template that was 100% green across all spike and staged-flip history.

### Shipped: SELinux sandbox copy-up in k3s.sh

The deterministic fix, ported from tuna-os/tunaOS#1725 (commits 507f510e,
8686a192; bats-tested against real overlayfs): after `install_pkgs
k3s-selinux` and before the explicit `semodule -i`, clear stale
`tmp`/`previous`, `cp -a` the whole sandbox up into the container's writable
layer, and `mv` it back — every subsequent rename is intra-layer. The %post
EXDEV warning still prints once (inherent to cross-layer rename); what
matters is that its broken fallback state is discarded. Driver-agnostic, no
infra dependency. Lands in `build_files/profiles/nuc/k3s.sh`; verification =
arc-spike `nuc-verify` job (bare `buildah bud`, production invocation shape)
on the reverted template — run 49044440392, **green**: rc=0, `Checks passed:
14`, `semodule -l` reached. The EXDEV warnings still print twice (`exdev=2`:
once in the %post, once in the explicit `semodule -i` commit cycle) — the
renames are NOT intra-layer after the copy-up; what the block actually does
is clear the stale `tmp`/`previous` debris so libsemanage's fallback lands on
clean targets and produces consistent state. The one `semodule: Failed!`
(`semodule_failed=1`) is the %post scriptlet's tolerated internal noise —
the explicit `semodule -i` is what killed every failing build, and it now
passes (rc=0 under `set -e` proves it).

## Sizing data (openspec task 3.1)

- Per-pod storage peaks (run 49032867154, 3-concurrent): kinoite 8.17 GiB,
  north 11.96 GiB; node `df_used` +~20 GiB total, ≥355 GiB free throughout.
- Memory: live `kubectl top` during flip run 49036497239: 2.1 / 1.8 GiB per
  ARC pod vs the 6Gi limit; node MemAvailable floor 52.6 GiB; zero
  OOM/evictions across every spike/probe/flip run.
- CPU: pods observed at 0.5–1.0 cores vs the 8-core limit.
- Verdict: 60Gi ephemeral / 6Gi memory / 8 CPU bounds hold with headroom.
  Storage peaks were measured on the bare template (every sizing run
  predates the emptyDir experiment); memory is unaffected by store location.
  The shipping shape is bare template + k3s.sh copy-up — first verified by
  nuc-verify 49044440392, then the post-patch production run.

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
mount_program, which complicates both explanations. Attempt 2 (`rerun --failed`: kinoite + north rebuilt on fresh pods;
nuc's attempt-1 success replayed, not rebuilt): run conclusion **SUCCESS**. Per-pod variance confirmed; mechanism
never identified. User decision: revert the emptyDir and land the deterministic
fix in the build instead. EmptyDir reverted (homelab `1930456`, HelmRelease
v4, ARS bare again); copy-up block ported into `k3s.sh` (arc-probe);
`nuc-verify` probe running as 49044440392.

**Known window (closed)**: from the revert until the k3s.sh patch landed on
main, any production run's nuc leg failed at semodule (no emptyDir, no
copy-up). Patch landed `2b0ccab`.

**Final all-ARC run `49044911281`: all six jobs SUCCESS** — first production
build of all three images on the bare template + copy-up. Timings vs the
2026-12-12 GitHub-hosted baseline: nuc job total 417 s; Build Image 219 s
(nuc) / 532 s (kinoite) / 689 s (north) vs baseline 76–289 s — ~2–3× slower
(three concurrent builds contending on one node, no persistent build cache;
the persistent-cache backlog trigger, design Decision 7, now has measured
justification); Grype 84–99 s and Push 59–219 s comparable to baseline.
Migration complete.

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