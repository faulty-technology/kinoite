# Update Log

Newest first. One bullet per change to the bundle's structure or metadata; a new
doc gets its family `index.md` line and a bullet here (see
[how-to/maintain-okf-bundle](how-to/maintain-okf-bundle.md)).

## 2026-12-29

- **New run**: [runs/2026-12-29-radiance-2130-code-higher-cap.md](runs/2026-12-29-radiance-2130-code-higher-cap.md) —
  Flash Next and Qwen4 code benches on 2.13.0, and LiveCodeBench's unanswered problems rerun at a
  131,072-token cap for Flash Next, Nano and Glimmer.

## 2026-12-28

- **New run**: [runs/2026-12-28-radiance-2130-glimmer-nano-code.md](runs/2026-12-28-radiance-2130-glimmer-nano-code.md) —
  Glimmer 1.5 and Nano on Polyglot and LiveCodeBench at two thinking levels each, and Glimmer's
  drafter depth.

## 2026-12-24

- **New decision**: [decisions/2026-12-24-one-radiance-server.md](decisions/2026-12-24-one-radiance-server.md) —
  one `radiance.service` replaces the four per-model units and adds Muse Glimmer 1.5.

## 2026-12-21

- **New run**: [runs/2026-12-21-radiance-2120-nano-speed.md](runs/2026-12-21-radiance-2120-nano-speed.md) —
  radeng speed sections on 2.12.0 for radiance-nano, radiance-flash2 and radiance-qwen4: nano
  prefills about 1.6× flash2 and decodes 216–235 tok/s flat to 128K, and ignores
  `enable_thinking: false`.
- **New decision**: [decisions/2026-12-21-one-radiance-engine-pin.md](decisions/2026-12-21-one-radiance-engine-pin.md) —
  every radiance unit runs one pinned engine, 2.12.0; the three 1.17.0 units (`radiance`,
  `radiance-fp8`, `radiance-flash`) are retired and `radiance-nano` (NemoChonk-Nano-95B-A7B) is
  added. `build_files/profiles/north/radiance.sh`, the suspend hook's unit lists in
  `services-north.sh`, [how-to/radiance.md](how-to/radiance.md), the overview and the README's
  stack table follow.

## 2026-12-14

- **Build change**: `build_files/profiles/north/radiance.sh` moves `radiance-iq8` from radiance
  2.2.0 to 2.9.0 (`IMAGE3`) and drops `IMAGE2`, which nothing else used.
- **Build change**: `.github/workflows/build.yml` restores GE-Proton (north) and Grype's
  vulnerability DB from the Actions cache; the GE-Proton pin moves to
  `build_files/profiles/north/ge-proton.env`, and `gaming.sh` uses the prefetched tarball when
  present.

## 2026-12-13

- **Build change**: `.github/workflows/build.yml` refuses to build unless buildah's store is on a
  real filesystem with kernel overlayfs, and checks the built image's `policy.json` and
  `rpmdb.sqlite` before pushing; `build_files/profiles/north/radiance.sh` runs `radiance-qwen4`
  with a bf16 KV cache.
- **New run**: [runs/2026-12-13-arc-fuse-overlayfs-corruption.md](runs/2026-12-13-arc-fuse-overlayfs-corruption.md) —
  ARC builds on the pod's overlayfs go through fuse-overlayfs and commit rewritten files as base
  bytes padded with NULs; an emptyDir store commits them correctly.

## 2026-12-06

- **Build change**: `build_files/profiles/north/radiance.sh` moves `radiance-qwen4` to radiance
  2.6.0 (`IMAGE3`) and drops its default effort, so `enable_thinking: false` is no longer
  refused; [how-to/radiance.md](how-to/radiance.md) and the README's stack table follow.
- **New run**: [runs/2026-12-06-radiance-260-qwen4.md](runs/2026-12-06-radiance-260-qwen4.md) —
  2.6.0 against 2.5.0 for Qwen4 on two R9700: thinking switches, decode step time, prefill.

## 2026-12-04

- **Build change**: `build_files/profiles/north/radiance.sh` adds `radiance-qwen4`, Qwen4-35B-A3B
  IQ8R on radiance 2.5.0 (`IMAGE3`, `/etc/radiance/radiance-qwen4.yaml`), with its own reasoning
  defaults since its template refuses `medium`; `kinoite-radiance-prepare` takes the `.rad`'s stem
  when it differs from the repo's name. `services-north.sh` stops and restores it across suspend;
  [how-to/radiance.md](how-to/radiance.md) covers it.
- **New run**: [runs/2026-12-04-radiance-250-qwen4-trial.md](runs/2026-12-04-radiance-250-qwen4-trial.md) —
  loads in 10–15 s, 181–388 tok/s single-stream, n-gram table on disk as fast as pinned in RAM
  and 19 GiB less pinned memory.

## 2026-11-22

- **Build change**: `build_files/profiles/north/radiance.sh` turns on radiance 2.2.0's drafting
  options for `radiance-flash2`: `draft-coupling: on`, `draft-verify: traversal`,
  `draft-depth: adaptive` with `num-speculative-tokens` 3 → 5, and `draft-suffix: on`.
  Unmeasured beyond a six-prompt smoke test (chat, unrecorded).

## 2026-11-21

- **Build change**: `build_files/profiles/north/radiance.sh` moves `IMAGE2` from radiance 2.1.0 to
  2.2.0 (`sha256:a7000897…`), so `radiance-flash2` and `radiance-iq8` run 2.2.0; the 1.17.0 units
  are unchanged.

## 2026-11-19

- **Build change**: `build_files/profiles/north/radiance.sh` adds `radiance-iq8`, the 27B as
  IQR 8-bit on radiance 2.1.0 with the 11-18 run's settings (`/etc/radiance/radiance-iq8.yaml`);
  `services-north.sh` stops and restores it across suspend; [how-to/radiance.md](how-to/radiance.md)
  covers it.
- **New run**: [runs/2026-11-19-radiance-210-flash-iqr-code.md](runs/2026-11-19-radiance-210-flash-iqr-code.md) —
  `radiance-flash2` (Flash Next IQR-V4 on 2.1.0) against 1.17.0 Flash Next: level on Polyglot and
  LiveCodeBench, about 1.8× the per-stream decode in real use.

## 2026-11-18

- **Build change**: `services-north.sh` adds `kinoite-llm-awake.{service,timer}` and
  `kinoite-llm-awake-hold.service` (user units, timer enabled globally): a KDE power inhibition
  while :8005 or :8000 has served a request in the last 30 minutes, so idle suspend no longer
  fires during remote sessions. [explanation/suspend-and-wake.md](explanation/suspend-and-wake.md)
  covers it.
- **Build change**: `build_files/profiles/north/radiance.sh` adds `radiance-flash2`, Flash Next
  IQR-V4 on radiance 2.1.0 (its own image pin and `/etc/radiance/radiance-flash2.yaml`), beside
  the three 1.17.0 units. `services-north.sh` stops and restores it across suspend;
  [how-to/radiance.md](how-to/radiance.md) covers it.
- **New run**: [runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md](runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md) —
  radiance 2.1.0 with IQ4R-L-V4 and IQ8R-dflash against 1.17.0 MXFP4 in one night; both
  IQR arms are slower everywhere and level on GSM8K at 150K.

## 2026-11-14

- **Build fix**: north's `host.alloy` `set_collectors` lacked `stat`, so
  `node_boot_time_seconds` was never exported and the dashboard uptime panel
  had no data. Added (Linux boot time comes from the `stat` collector per
  node_exporter's README, not a separate boottime collector).
- **Build fix**: `gpu-metrics.sh` emitted invalid `# TYPE` values (`bytes`, `celsius`,
  `watts`, `rpm`) — the Prometheus text parser rejects unknown types and drops the whole
  file, so `north_gpu_*` never reached Alloy's textfile collector
  (`node_textfile_scrape_error=1`). All gauges now declare `gauge`; units stay in the
  metric names. Verified against `prometheus/common/expfmt/text_parse.go`.
- **New decisions**: [decisions/2026-11-14-north-host-metrics-alloy-unix-exporter.md](decisions/2026-11-14-north-host-metrics-alloy-unix-exporter.md)
  (north host telemetry via Alloy's built-in `prometheus.exporter.unix` + read-only `/host/*`
  mounts) and [decisions/2026-11-14-north-gpu-metrics.md](decisions/2026-11-14-north-gpu-metrics.md)
  (R9700 gauges from a `runtime_status`-gated timer; clocks via hwmon `freq1/freq2`, not pp_dpm).
- **Build change**: `alloy.sh` bakes `/proc`, `/sys` and `/` read-only into the quadlet as
  `/host/*`; north's `telemetry.sh` adds `/etc/alloy/host.alloy` (`node_*` + textfile),
  `gpu-metrics.sh` installs `kinoite-gpu-metrics.{service,timer}`; nuc gains
  `igpu-metrics.sh` (i915 `gt_*` freq gauges into node-exporter's textfile dir) and its timer
  enablement in `services-nuc.sh`.
- **New run**: [runs/2026-11-14-nuc-nfs-boot-race.md](runs/2026-11-14-nuc-nfs-boot-race.md) —
  on one nuc boot the Unraid mounts timed out 30 s after `tailscale-online.target`, while CSI NFS to the
  same server worked 16 s later.
- **Build change**: `build_files/profiles/nuc/nfs.sh` adds `kinoite-nfs-wait.service`, which holds both
  Unraid mounts until 100.77.22.80:2049 accepts TCP, for up to 90 s.
- **New decision**: [decisions/2026-11-14-nuc-journal-alloy-quadlet.md](decisions/2026-11-14-nuc-journal-alloy-quadlet.md) —
  the nuc's host journal ships from an image-baked Alloy Quadlet, not the privileged DaemonSet.
- **Build change**: the Alloy agent moves to shared `build_files/scripts/alloy.sh`
  (`/etc/alloy/journal.alloy`); north adds `/etc/alloy/radiance.alloy`; the nuc image ships it too.
- **New decision**: [decisions/2026-11-14-north-telemetry-alloy-otlp.md](decisions/2026-11-14-north-telemetry-alloy-otlp.md) —
  north pushes radiance `/metrics` and its journal to the nuc's OTel collector from an Alloy agent.
- **Build change**: `build_files/profiles/north/telemetry.sh` ships `/etc/alloy/config.alloy` and
  the enabled system Quadlet `alloy.container`; [how-to/radiance.md](how-to/radiance.md) gains
  "Metrics and logs".

## 2026-11-09

- **New run**: [runs/2026-11-09-north-sunshine-503.md](runs/2026-11-09-north-sunshine-503.md) —
  Moonlight Error 503 on every codec traced to the image drop-in's hard-coded
  `WAYLAND_DISPLAY=wayland-0` while KWin runs on `wayland-1`; superseded same day by
  `/usr/libexec/sunshine-wayland-env`, which resolves a live socket for both Sunshine units.
- **Build change**: `build_files/profiles/north/sunshine.sh` — the pinned `Environment=WAYLAND_DISPLAY`
  is gone from the Sunshine drop-in and from `sunshine-virtual-monitor.service`; both now read
  `EnvironmentFile=-%t/sunshine-wayland.env`.
- **Updated how-to**: [how-to/stream-with-sunshine.md](how-to/stream-with-sunshine.md) —
  added an Error 503 section (startup log → `kscreen-doctor -o` → restart → plug on a dGPU
  port), self-contained for read-on-the-box use.

## 2026-11-08

- **New decision**: [decisions/2026-11-08-drop-r9v.md](decisions/2026-11-08-drop-r9v.md) —
  R9V removed from the north image; `radiance-flash` serves the same model at
  2×+ the decode, 8 sequences and 200K.
- **Removed**: `how-to/r9v.md` (shipped runbook) and its `how-to/index.md` line.
- **New run**: [runs/2026-11-08-radiance-1170-flash-next.md](runs/2026-11-08-radiance-1170-flash-next.md) —
  Qwen3.8 Flash Next on radiance 1.17.0, ad hoc: Polyglot 87.6% against the 27B's
  66–68% (p ≤ 2e-11), LiveCodeBench 68.6% against 64–66%; single-stream decode level
  with the 27B, multi-stream about half.

## 2026-11-07

- **New run**: [runs/2026-11-07-radiance-1170-fp8-vs-mxfp4.md](runs/2026-11-07-radiance-1170-fp8-vs-mxfp4.md) —
  radiance 1.17.0 against 1.8.1 and FP8 against MXFP4, the 10-18 harness at 235 W:
  1.17.0 faster everywhere; FP8 decode 17–36% slower, GSM8K 477 against 480 of 500.
- **New run**: [runs/2026-11-07-radiance-1170-code-fp8-vs-mxfp4.md](runs/2026-11-07-radiance-1170-code-fp8-vs-mxfp4.md) —
  Aider Polyglot and LiveCodeBench, thinking on: FP8 67.6/66.0% against MXFP4
  66.2/64.2%, level; FP8's Polyglot first try 29.8% against 22.2% (p = 0.008).

## 2026-10-29

- **New run**: [runs/2026-10-29-nuc-tev1-systemone.md](runs/2026-10-29-nuc-tev1-systemone.md) —
  Tev1 4B on the same six NUC samples as Clef-flash: 6/6 expected answers,
  1.1–1.6× faster, one scoring pass per question.

## 2026-10-24

- **New run**: [runs/2026-10-24-nuc-clef-flash-systemone.md](runs/2026-10-24-nuc-clef-flash-systemone.md) —
  six `/v1/systemone` samples against Clef-flash on the NUC from the tailnet: 6/6
  expected answers, ~100–118 tok/s prefill, 2.5 s for short calls, 89 s at 6,950 tokens.

## 2026-10-21

- **Migration**: `docs/` became the OKF v0.2 bundle directly. Frontmatter added to
  every doc (metadata only — bodies untouched), one `index.md` per family plus a root
  `index.md`, and this log created. Supersedes
  [decisions/2026-10-20-okf-pointer-bundle.md](decisions/2026-10-20-okf-pointer-bundle.md);
  see [decisions/2026-10-21-docs-is-the-bundle.md](decisions/2026-10-21-docs-is-the-bundle.md).
- **Cutover complete**: `okf/` pointer layer removed; `okf-base.yaml` roots repointed to
  `./docs`; `okflint validate --manifest okf-base.yaml` conformant. The five shipped
  runbooks' `install -D` lines are untouched (frontmatter is inert to their readers).
- **New decision**: [decisions/2026-10-21-drop-libfprint-moc2-custom-build](decisions/2026-10-21-drop-libfprint-moc2-custom-build.md) —
  the custom libfprint-moc2 build chain is removed from the base image; stock floating
  `libfprint` returns.
