---
type: Decision
date: 2026-12-21
subject: Every radiance unit runs one pinned engine image, radiance 2.12.0; the three 1.17.0 units are retired, and NemoChonk-Nano-95B-A7B is added on the same pin
---

# One radiance engine pin

## Decision

`build_files/profiles/north/radiance.sh` pins one engine image, `IMAGE`, and every unit runs it.
A model that needs a newer engine moves every unit to that engine; it does not get a pin of its
own. The pin is radiance 2.12.0
(`sha256:492916619739d14bfa5fb972c5e6a87f0d8e0637e65044f7b3daf2873d4460e8`).

The three units on engine 1.17.0 are retired:

- `radiance`: Qwen3.8 27B MXFP4.
- `radiance-fp8`: Qwen3.8 27B FP8.
- `radiance-flash`: Flash Next, FP8 trunk with IQ4R experts.

With them goes the second way of configuring a unit. 1.17.0 took command-line flags, and 2.x
reads a YAML file. Every unit is now YAML.

Four units remain: `radiance-flash2`, `radiance-iq8` and `radiance-qwen4`, which were on 2.9.0,
and the new `radiance-nano`. `radiance-nano` serves StillDeadcode's
`mistral-5-nano-iq8r-rtn.rad`, which is NemoChonk-Nano-95B-A7B-Preview, as model id
`NemoChonk-Nano-95B-A7B`, with its model card's two-card settings unchanged.

`radiance-qwen4` now sets `kv-cache-dtype: bf16` explicitly. Before, it got bf16 from the
engine's default. 2.12.0's changelog says "updated serving defaults" without listing them, so a
default can't be relied on across a bump.

## Why

The pins were growing one at a time. The 2.x units had already moved together, to 2.2.0 and
then to 2.9.0, while 1.17.0 stayed behind for three units, and NemoChonk would have needed a
third pin (2.11.0 is its minimum). Two engines meant two code paths in `write_unit`, two sets of
shared defaults, and two sets of unit descriptions in the runbook.

The 1.17.0 units were already superseded:

- **Flash Next:** `radiance-flash2` scored level on code with `radiance-flash` and decoded about
  1.8× faster per stream in real use
  ([runs/2026-11-19-radiance-210-flash-iqr-code](../runs/2026-11-19-radiance-210-flash-iqr-code.md)).
  It is the unit in daily use.
- **27B:** `radiance-iq8` is the 2.x counterpart of the 27B units.

## What this gives up

- **The fastest 27B path.** On 2.1.0, IQ8R decoded 20–38% slower than 1.17.0 MXFP4, and its
  prefill was 7–12% slower
  ([runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4](../runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md)).
  The 27B is not the model in use, so this is accepted rather than fixed. 2.x cannot load the
  MXFP4 or FP8 files.
- **The measurements.** 2.12.0 is unmeasured for every unit. The changelog for 2.9.0 through
  2.12.0 (radiance.stilldeadco.de/changelog, read 2026-12-21) has no statement about `.rad`
  compatibility, so whether 2.12.0 loads the three existing files is unverified until each unit
  is started once. None of the keys the units set was renamed or removed in that range. The one
  removal, disk-backed checkpoints (`--checkpoint-dir`), is not used here.

## Rejected alternatives

- **A fourth pin, `IMAGE4` at 2.11.0, for NemoChonk alone.** It would leave three engines in one
  script, with only one model on each of the newest two.
- **Pin 2.11.0 for everything.** By its own changelog, 2.11.0 regressed Flash Next's MTP draft
  acceptance, and 2.12.0 fixed it: "Restored grouped qwen4exp_fp8 MTP pre-fc normalization
  (ngroup = hc.hc), fixing the 2.11.0 Flash-Next MTP acceptance regression".
- **Keep the 1.17.0 units beside a single 2.x pin.** It keeps both config paths and about 172 GB
  of `.rad` files on north for units nothing uses.
