---
type: Run
date: 2026-12-13
subject: "ARC-built images commit files rewritten over a base layer as base bytes padded with NULs"
harness: "Hand-made probe pods in arc-runners on the nuc (kubectl, off-repo scripts in the session scratchpad): overlay-probe, the bare arc-kinoite template (arc-build-runner:2.339.0-b2, privileged, no volumes); overlay-probe2, the same plus an emptyDir (sizeLimit 25Gi, fsGroup 1001) at /home/runner/.local/share/containers. Rootless buildah 1.33.7, fuse-overlayfs 1.13-dev, node kernel 7.3.8-200.fc44. Field evidence read on kinoite-north over ssh."
box: kinoite-north, nuc
---

# ARC-built images commit files rewritten over a base layer as base bytes padded with NULs

## What was measured

`sudo bootc update` on north failed: `invalid policy in "/etc/containers/policy.json": invalid
character '\x00' after top-level value`. North had booted `kinoite-north` digest
`sha256:797e53b6…`, the first north image built on `arc-kinoite`
([2026-12-12-arc-nuc-semodule-overlayfs](2026-12-12-arc-nuc-semodule-overlayfs.md)). The
previous deployment, `sha256:ccd828e2…`, was built on GitHub-hosted runners.

On the box: the two deployments' files compared, a scan of `/usr` for files newly ending in NUL,
`rpm -Va`, and SQLite `pragma integrity_check` on each deployment's `rpmdb.sqlite`.

In the pods: a Containerfile `FROM quay.io/fedora/fedora-kinoite:44` with `RUN rm /opt && mkdir
/opt`, then one RUN that rewrites `/etc/containers/policy.json` to 635 bytes and appends 8 MiB to
`/usr/share/rpm/rpmdb.sqlite`, printing both sha256 inside the RUN, then `RUN true`;
`buildah bud --layers=false`, twice a pod, each output's sha256 read from the committed image.
Variants with a single RUN, with `buildah run` + `buildah commit`, and on `fedora-bootc:44`.

## Numbers

**North, image `797e53b6…`:**

| File | ARC-built image | Previous image (GitHub-hosted) |
|---|---|---|
| `/usr/etc/containers/policy.json` | 635 bytes: the base image's stock 256-byte policy, then 379 NUL | 635 bytes, the signing policy from `signing.sh` |
| `/usr/share/rpm/rpmdb.sqlite` | integrity_check: hundreds of `btreeInitPage() returns error code 11`, pages ~24,600–27,000 | `ok` |

`rpm -Va` on the ARC image: `database disk image is malformed`, headers skipped. The `/usr` scan
found no other file that existed in the previous image and now ends in NUL; it cannot see a
rewrite that shrank a file.

**Pods, the policy.json/rpmdb reproduction:**

| Pod | Store | Build | Inside the RUN | Committed | NUL in policy.json |
|---|---|---|---|---|---|
| overlay-probe (1st pod) | pod overlayfs | 1st | `b2d18cfe…` / `4f3b817b…` | `2c09acb4…` / `96236e82…` | 379 |
| overlay-probe (2nd pod) | pod overlayfs | 1st | `b16dfb00…` / `ac6ba83f…` | `2c09acb4…` / `96236e82…` | 379 |
| overlay-probe (2nd pod) | pod overlayfs | 2nd | `86f62bf3…` / `f519c99b…` | same | 0 |
| overlay-probe2 | emptyDir, XFS | 1st | `a80bd759…` / `da6bf354…` | same | 0 |
| overlay-probe2 | emptyDir, XFS | 2nd | `855629eb…` / `b01de67c…` | same | 0 |

The two corrupted commits are byte-identical across pods although the content written differed:
the committed file is the lower layer's bytes extended with zeros to the new size, as on north.
The committed layer's `diff/` directory already holds the bad file. `buildah info` reports
`Backing Filesystem: overlayfs`, `Native Overlay Diff: false` on the bare pod, and every layer
mount there is a `fuse-overlayfs` process; on the emptyDir pod, `xfs`, `true`, and no
`fuse-overlayfs` process.

Not reproduced on the bare pod: the same rewrite on `fedora-bootc:44` (`buildah run` + commit,
bud with one RUN, bud with RUN + `RUN true`), and on `fedora-kinoite:44` without the `rm /opt`
step and the rpmdb append, each run after the pod had already built once. Which condition the
first-build corruption needs beyond a fresh store was not isolated.

**The guards added to `.github/workflows/build.yml`, run in the pods:** `Check build store`
exits 1 on the bare pod and 0 on the emptyDir pod. `Verify image files` fails the corrupted
commit with `policy.json contains NUL bytes`, and passes, on the emptyDir pod, a kinoite build
that rewrote policy.json to a reject-default policy and ran `dnf install htop`.

## What it means

Rootless buildah whose store sits on the pod's overlayfs rootfs runs every layer through
fuse-overlayfs 1.13, and the first build in a fresh store commits files rewritten over a base
layer as the base bytes padded with NULs. Every production job is a fresh pod, so every ARC-built
image is exposed; north's is confirmed, kinoite's and kinoite-nuc's were not checked. The emptyDir store, reverted in
[2026-12-12-arc-nuc-semodule-overlayfs](2026-12-12-arc-nuc-semodule-overlayfs.md) for per-pod
variance, uses kernel overlayfs and committed correctly; the build now refuses to run on any
other store, so that variance fails the job instead of shipping. Why fuse-overlayfs loses the
data is not established.
