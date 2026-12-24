---
type: Decision
date: 2026-12-24
subject: One radiance.service serves every model and swaps them on request, replacing the four per-model units; Muse Glimmer 1.5 is added
---

# One radiance server

## Decision

`radiance.service` replaces `radiance-flash2`, `radiance-iq8`, `radiance-qwen4` and
`radiance-nano`. It serves all of their models, plus Muse Glimmer 1.5 30B, from one process on
:8005, and a request's model id picks the one on the cards. Per-model settings carry over
unchanged. It follows from
[2026-12-21-one-radiance-engine-pin](2026-12-21-one-radiance-engine-pin.md): with one engine,
separate units bought nothing.

- **One model at a time** (an `exclusive` group).
- **Nano parks to host RAM with a 4 GiB prefix tier; the rest unload.**
- **A swap waits up to 10 minutes for running replies.** At the engine's 30 s, a request for
  Glimmer ended a long Nano reply with HTTP 429 (`shiptest.py`, 2026-12-24). `swap-hold` did not
  prevent it within an exclusive group; `drain-timeout: 10m` did.
- **Nothing preloads.** `/health` answers 503 while a preloaded model is swapped out.
- **Flash Next and the 27B get their own ids.** Both answered `Qwen3.8`, which now means Flash Next.

## Why

Measured on north, radiance 2.13.0, 2026-12-23, by `~/bench/radeng/swaptest.py`,
`swaptestB.py`, `deeptest.py` and, on 2026-12-24, `glimswap.py`. Times are to the end of a 16-token
reply, one or two samples each.

| | engine defaults | as shipped |
|---|---|---|
| Nano to another model | 6–14 s | 7–14 s |
| Back to Nano with a 24K conversation | 7–10 s, nothing cached | 8–9 s, 20,480 tokens cached |
| Qwen4's KV pool | 295,212 tokens | 1,010,324 tokens |
| Lowest free host RAM seen | 4.4 GiB | 9.4 GiB |

A 228K-token Nano conversation came back in 9.2 s with 225,280 tokens cached. Cold, it took 21.5 s.

Glimmer, on the radeng sections of
[runs/2026-12-21-radiance-2120-nano-speed](../runs/2026-12-21-radiance-2120-nano-speed.md)
(`bench-GLIM15.jsonl`, against `bench-NANO2130.jsonl` for Nano, both on 2.13.0): prefill
4,334 to 3,150 tok/s from 8K to 128K against Nano's 12,223 to 10,794, and decode 122–172 tok/s
against 209–231.

## What this gives up

- Two clients on two models swap each other out in turn.
- Conversations on every model but Nano are re-read after a swap.
- A start fetches every missing model file, not one.

## Rejected alternatives

- **Keep the four units.** Switching needs a shell on north, and a fifth model needs a fifth unit.
- **The engine's default sharing.** The left column above.
- **A host tier for every model.** Not tried: parked models pin host RAM, which the defaults
  already ran down to 4.4 GiB.
