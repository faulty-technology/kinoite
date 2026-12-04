---
type: Run
date: 2026-12-04
subject: "radiance 2.5.0 Qwen4-35B-A3B IQ8R on two R9700: load, effort levels, n-gram placement, speed"
harness: "Hand-started podman run of the radiance-qwen4 unit's options as a transient user unit (~/qwen4-trial.sh, off-repo, on the box); ~/qwen4-smoke.py, ~/qwen4-eff.py and ~/qwen4-speed.py (off-repo, on the box) against :8005. Raw: ~/qwen4-trial-disk.log, the engine's startup report with the n-gram table on disk; the RAM arm's report was overwritten."
box: kinoite-north
---

# radiance 2.5.0 Qwen4-35B-A3B IQ8R on two R9700: load, effort levels, n-gram placement, speed

## What was measured

A short trial before shipping `radiance-qwen4`, on 2026-12-04 between 10:32 and 10:48 EST, with
`radiance-flash2` stopped for it. Smoke tests and a small speed check; no quality bench.

**Engine:** radiance 2.5.0, `sha256:8d34f9ae…`, released that morning.

**Model:** `StillDeadcode/qwen4-35b-a3b-iq8r-rtn` at revision `7e3f4bf`, file
`qwen4-35b-a3b-iq8r-df2.rad`, sha256 `0d1e5635…`, 58.2 GB. Every GEMM weight is rotated int8
(RTN), with a merged DFlash2 drafter.

**Settings:** the model card's YAML (`tp: 2`, `max-model-len: 200000`, `max-num-seqs: 16`,
`kv-cache-dtype: i8`, `checkpoint-slots: 32`) plus the shipped units' sampling defaults, served
as model id `Qwen3.8`. Two arms differed only in `ngram-placement`: unset, which the engine
resolved to `ram`, and `disk`. A third start checked the YAML `radiance.sh` renders.

**Speed harness:** three prompts asking for long answers, run one at a time, then four at once.
`max_tokens` was 1,500, `reasoning_effort` was `none` and the temperature was 0.7. Speed is
completion tokens divided by wall time, including prefill. Prefill used one 41,425-token prompt
with `max_tokens` 20. The power cap was 235 W a card.

## Numbers

**Load:** serving 10–15 s after start on every start.

**Memory, from the engine's startup report:**

| | n-gram `ram` (auto) | n-gram `disk` |
|---|---|---|
| VRAM weights a card | 17.91 GiB | 17.91 GiB |
| KV cache a card | 12.39 GiB, 2,104,532 tokens, 10.5 sessions at 200,000 | same |
| Host memory pinned by the process | 22.43 GiB | 3.36 GiB |

With `ram`, 19.07 GiB of the pinned memory is the n-gram table. All 256 experts stay resident in
VRAM in both arms.

**Speed, tok/s:**

| | `ram` | `disk` | `disk`, second pass |
|---|---|---|---|
| Single stream, prompt 1 / 2 / 3 | 181 / 388 / 242 | 187 / 385 / 235 | 187 / 357 / 245 |
| Four at once, per stream | 102–202 | 96–178 | 104–198 |
| Four at once, combined | 450 | 446 | 433 |
| Prefill, 41,425 tokens | 12,758 (3.25 s) | 12,648 (3.28 s) | prefix-cache hit |

The 41,425-token prompt counted 2,500 lines correctly in every arm. A tool call (one
`get_weather` tool) came back as a well-formed `tool_calls` entry.

**Reasoning effort:** the chat template takes `low`, `high` and `xhigh`. The server also takes
`none` and `minimal`, which turn thinking off. With the shipped units' `reasoning-effort: medium`,
the engine warned at start that the template refuses it, and every request without its own
effort got HTTP 400. The same happened for requests sending `medium` or `off`. With
`reasoning-effort: high` and the map `{medium: high, max: xhigh, minimal: low}`, no effort,
`medium`, `high`, `max`, `minimal`, `low` and `none` were all answered.

**memlock:** the engine reported `memlock 8.00 MiB` despite `--ulimit memlock=-1`. It warned
that pinned ranges past the limit stay swappable. `radiance-flash2`'s journal shows the same
8 MiB.

## What it means

Reading the n-gram table from disk costs nothing measurable at these depths and frees 19 GiB of
host RAM, so the unit sets `ngram-placement: disk`. The card's settings fit both cards whole,
with KV room for ten full-length sessions. The Qwen3.8 units' reasoning defaults cannot be reused
for Qwen4: its unit needs its own. Quality is not measured here.
