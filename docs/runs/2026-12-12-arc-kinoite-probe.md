---
type: Run
date: 2026-12-12
subject: arc-kinoite capability probe — final evidence and corrections
harness: GitHub Actions ARC probe workflow (.github/workflows/arc-probe.yaml, branch arc-probe)
box: nuc / arc-runners namespace, ARC scale set arc-kinoite
---

# arc-kinoite probe: final evidence

## Verdict

All probe capabilities proven green on `arc-kinoite` pods, twice consecutively:

- runs `49029164899` (commit `081f2dd`) and `49029267402` (commit `55ac841`),
  both `success`, zero annotations.
- checkout, toolchain present, daemonless buildah bud/mount/rm cycle, gh auth
  under the installation token covering this repo, dependency-graph snapshot
  POST, SARIF upload, OIDC endpoint present.
- **workflow-token ghcr push**: `docker/login-action@v4` + `buildah push`
  (same credential shape as build.yml's push leg) — pushed and verified.
- **attestation push**: `actions/attest-build-provenance@v4` against the
  pinned kinoite-nuc digest — verified registry-side, below.

## Attestation verification (registry-side)

ghcr does not serve the `/referrers/<digest>` API for this repo (MANIFEST_UNKNOWN
even for control digests); the delivered mechanism is @sigstore/oci's fallback:
a referrers *index* artifact under tag `sha256-<hex>`. That index exists for
kinoite-nuc digest `sha256:3305889a…03632a` with four sigstore-bundle children:

| child digest | created (UTC) | origin |
|---|---|---|
| `sha256:609aa8e1…` | 2026-12-12T03:21:10Z | production build.yml (provenance) |
| `sha256:43e3e20c…` | 2026-12-12T03:21:15Z | production build.yml (SBOM) |
| `sha256:d58e0ea6…` | 2026-12-12T21:35:24Z | probe run 49029164899 |
| `sha256:736d83a6…` | 2026-12-12T21:36:22Z | probe run 49029267402 |

Each probe child's timestamp falls inside its run's window (created→updated),
so the artifacts are conclusively the probe's pushes. The 03:21Z pair shows
production attestation has been working all along on GitHub-hosted.

## Failure history and root causes (for the record)

Earlier probe runs failed for distinct, each-fixed reasons:

1. **Corrupted digest** — the agent harness's input-redaction mangled a
   64-hex digest literal in tool payloads (`sha256…` without colon). Fixed by
   storing the digest in `.github/workflows/arc-probe.digest`, written only by
   a shell pipeline, validated with `^[^:]+:[0-9a-f]{64}$`. Lesson: never pass
   high-entropy literals through edit/write tools.
2. **`packages: read`** in the probe's permissions block — the credential file
   faithfully propagated the read scope into the push. Fixed to `packages:
   write` (matches build.yml).
3. **One unexplained OCIError** (run `49028495154`, commit `47a9746c`, with
   packages:write already in place): cause never isolated — @sigstore/oci
   wraps the real error in an `OCIError` whose message GitHub surfaces in the
   annotation while the detail goes only to step logs (Forbidden for this
   token). It stopped occurring once the credential file came from
   `docker/login-action@v4` and a push smoke ran before attest; both changes
   landed together, so the fix cannot be attributed to either one alone.
   Production uses docker/login-action, the proven shape.
4. **Test-harness artifacts** (debug-pod tests, not production concerns):
   podman login wrote its runtime auth file where buildah's default lookup
   did not read it under `kubectl exec`, producing anonymous-push 403s; and
   the App *installation* token is denied package writes for this account
   ("installation not allowed to Write organization package"). Production
   pushes use the workflow GITHUB_TOKEN, which is unaffected — proven by the
   push smoke.

## Correction to homelab commit bb48591

That commit (task 2.3) claimed "probe green (8/8 capabilities)" including
attestation push. **At that time attestation had never succeeded** — the
earliest apparent success was masked by `continue-on-error` (since removed),
and later runs failed deterministically on the corrupted digest. The
attestation leg is proven only as of runs 49029164899/49029267402 above.

## Cleanup debt

The push smoke left two junk versions in ghcr.io/faulty-technology/kinoite-nuc:

- version `1754620227` — tagged `arc-probe-smoke` (FROM-scratch, ~0 bytes)
- version `1754616629` — untagged orphan of the same image from run 49029164899

No API path exists from here: workflow tokens cannot declare
`admin:delete_package`, and the App installation has no package access to this
user account's packages. Delete via the package versions UI, or re-authorize a
token with `delete:packages`.
