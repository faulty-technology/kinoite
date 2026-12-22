---
type: Run
date: 2026-12-21
subject: "radiance 2.12.0 speed: NemoChonk-Nano-95B-A7B against Flash Next IQR-V4 and Qwen4-35B-A3B"
harness: "~/bench/nano-speed.sh (off-repo, on the box) under ~/bench/radeng/inh-run.sh as a transient user unit: the shipped radiance-nano, radiance-flash2 and radiance-qwen4 units in turn, each through ~/bench/radeng/run-client.sh with SECTIONS=control,depth,conc,turns, max depth 128000 and no GSM8K. run-client.sh now takes the model id from /v1/models instead of a fixed Qwen3.8 (backup run-client.sh.pre-nano); radeng-bench.py is unchanged. Raw: ~/bench/radeng/bench-{NANO2120,F2-2120,Q4-2120}.{jsonl,log}, sanity/toolcheck/think-*.json|txt, metrics-pre/post-*.txt, serve-*.log, ~/bench/nano-speed.log"
box: kinoite-north
---

# radiance 2.12.0 speed: NemoChonk-Nano-95B-A7B against Flash Next IQR-V4 and Qwen4-35B-A3B

## What was measured

Three shipped units on radiance 2.12.0, in one window, 21:38–21:45, one after
another on both R9700s at the 235 W cap. Each unit ran with its shipped YAML:

- `radiance-nano`: NemoChonk-Nano-95B-A7B, `mistral-5-nano-iq8r-rtn.rad`, with
  the model card's two-card settings (1,048,576-token window, 8 sequences, FP8 KV,
  MTP drafting up to 7).
- `radiance-flash2`: Qwen3.8 Flash Next IQR-V4 (200,000 window, 8 sequences, int8
  KV, MTP drafting up to 5).
- `radiance-qwen4`: Qwen4-35B-A3B IQ8R (300,000 window, 16 sequences, bf16 KV,
  DFlash2).

`radeng-bench.py` ran the control, depth, conc and turns sections to 128K, with
temperature 0. Every request carries `chat_template_kwargs:
{enable_thinking: false}`. Speed only: no GSM8K, and no code benches.

This was nano's first start on this box. It loaded in 12.1 s.

## Numbers

Decode rates include speculative drafting, so they move with acceptance and with
what the model writes.

| | nano | flash2 | qwen4 |
|---|---|---|---|
| KV pool, full-length sessions (startup report) | 1.0 at 1,048,576 | 1.8 at 200,000 | 3.6 at 300,000 |
| Control decode, tok/s (rust, python, prose, 2 reps) | 196–211 | 232–303 (first rep 185) | 215–364 |
| Cold prefill, tok/s, 8K → 128K | 12,076 → 11,095 | 7,212 → 7,127 | 14,536 → 14,204 |
| Decode after a hit, tok/s, 8K / 32K / 64K / 128K | 216 / 235 / 216 / 216 | 271 / 282 / 268 / 131 | 267 / 259 / 292 / 290 |
| Hit TTFT, s, 8K–128K | 0.24–0.31 | 0.09–0.27 | 0.21–0.29 |
| conc: 1 / 2 / 4 fresh 45K prompts, wall s | 4.95 / 10.05 / 20.83 | 7.03 / 13.38 / 26.78 | 3.97 / 7.47 / 15.69 |
| turns: first-turn TTFT at ~110K, s | 10.3 | 15.3–15.5 | 7.7 |
| turns: later-turn TTFT, s | 0.13–0.25 | 0.31–0.55 | 0.22–0.34 |
| turns section, s | 28.7 | 36.6 | 20.7 |

Checks:

- **Tool call (thinking off):** all three returned one well-formed `get_weather`
  call.
- **Thinking-on reply:** all three answered "is 221 prime?" correctly.
- **Sanity:** "17*23, number only", thinking off, 20 tokens. flash2 and qwen4
  answered `391`. nano returned empty content with `finish_reason: length`: all
  20 tokens were reasoning ("I need to respond with the number only. 17*23 = 391.
  Make sure").

## What it means

**nano does not honour `enable_thinking: false`.** It reasons anyway, so in
every section it wrote reasoning tokens where the Qwen units wrote answer tokens.
Its decode and TTFT figures are still tokens through the same engine, but its
output text differs from the other two arms. Which request field turns its
thinking off, if any, is unchecked.

**Prefill:** nano is about 1.6× flash2 at every depth, and about 0.8× qwen4.

**Decode:** nano holds 216–235 tok/s from 8K to 128K with no fall-off.
- To 64K it is about 20% below flash2 and qwen4.
- At 128K flash2 halved, to 131 tok/s, and nano was 65% faster than it. That
  128K flash2 figure is one sample.

**Concurrency:** four fresh 45K prompts took about four times one prompt on all
three units. So these prefills ran one after another, the same as in the
2026-09-20 sweep. nano's 20.8 s sits between qwen4's 15.7 s and flash2's 26.8 s.

**Pool:** at its 1M window nano's pool holds one full-length session. The card's
window and 8 sequences are sized well past these cards. Sessions under pi's
compaction point share the pool, so the full window is the only case where it
runs short.

**Not measured:** quality and code, and any setting other than the model card's.
