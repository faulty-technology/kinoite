---
type: How-To
title: "kinoite-north: radiance model server (rootless Quadlet)"
description: "One rootless Quadlet unit, radiance.service, on StillDeadcode's radiance engine 2.13.0 (C++/HIP, no vLLM), serving five models on one port and swapping them by the model id in a request: NemoChonk-Nano-95B-A7B, Qwen4-35B-A3B, Qwen3.8-Flash-Next, Qwen3.8-27B and Muse-Glimmer-1.5-30B. Not enabled."
---

# kinoite-north: radiance model server (rootless Quadlet)

> Paths beginning `docs/` are in the source repo, not on this machine. The
> runbooks beside this one (`vllm.md`, `lemonade.md`, `llamafactory.md`,
> `radiance.md`) are here in `/usr/share/kinoite/`.

One unit, `radiance`, serves five models on StillDeadcode's radiance engine
2.13.0 (C++/HIP, no vLLM), on port 8005:

| Model id                 | Model                                     | File   |
| ------------------------ | ----------------------------------------- | ------ |
| `NemoChonk-Nano-95B-A7B` | Mistral 5 Nano, MoE, IQ8R + MXFP4         | 59 GB  |
| `Qwen4-35B-A3B`          | MoE, IQ8R                                 | 58 GB  |
| `Qwen3.8-Flash-Next`     | 177B MoE, IQR-V4. Also answers `Qwen3.8`  | 122 GB |
| `Qwen3.8-27B`            | IQ8R                                      | 31 GB  |
| `Muse-Glimmer-1.5-30B`   | dense, IQ8R                               | 37 GB  |

It is not enabled. A loaded model takes both cards, so stop the other stacks first:

    systemctl --user stop north-llm-pod lemonade llamafactory
    systemctl --user start radiance
    journalctl --user -u radiance -f
    curl -s http://127.0.0.1:8005/health

Run `systemctl --user daemon-reload` first after an OS update.

## Switching models

Name another model id in the request. One model is on the cards at a time; the
request waits while the engine swaps, about 7–14 s
(docs/decisions/2026-12-24-one-radiance-server.md). The first request after a
start loads its model the same way.

- **Nano keeps its conversations** while swapped out, up to 4 GiB of them in host
  RAM. The other models unload, and re-read a conversation when they return.
- **Two clients on two models take turns.** A swap waits up to 10 minutes for
  running replies to finish, then cuts them off.

See what is loaded, load a model ahead of time, or free the cards:

    curl -s http://127.0.0.1:8005/admin/fleet
    curl -s -X POST http://127.0.0.1:8005/admin/models/Qwen4-35B-A3B/load
    curl -s -X POST http://127.0.0.1:8005/admin/models/Qwen4-35B-A3B/unload

## The API

The OpenAI API is at `http://127.0.0.1:8005/v1`, loopback only and
unauthenticated. An `Authorization` header is accepted and ignored.

The engine also serves `/v1/messages` (Anthropic), `/metrics`, `/stats`,
`/sessions` (what the prefix cache holds) and `/diagnostics` (every option, where
its value came from, and what on this box costs speed).

## The first start downloads the models

1. Pulls the pinned image if it is not already here.
2. `kinoite-radiance-prepare` downloads each model's pinned `.rad` file into
   ~/.local/share/models/radiance-engine and checks its sha256. A later start
   skips what is there. All five are about 310 GB.

The unit allows four hours for it.

## Each model's settings

They are in `/etc/radiance/radiance.yaml`, mounted into the container. To try a
change, edit that file and restart the unit. An OS update replaces it.

The engine prints a model's KV pool when it loads:

    journalctl --user -u radiance | grep 'kv: the pool'

### `Qwen3.8-Flash-Next`

Qwen3.8 Flash Next, the 177B MoE, as `qwen3.8-next-flash-iqr-v4.rad`: IQR-V4
experts, MTP drafting.
- **It needs host RAM.** The routed experts don't fit both cards. A 12 GiB pool
  of them stays pinned in host memory, and there is a 4 GiB host tier for the
  prefix cache. Pinned memory can't be swapped. Don't load it mid-game.
- **The context is 200,000 tokens,** the model card's serving window.
- **Earlier turns' reasoning is dropped:** `chat-template-kwargs:
  {preserve_thinking: false}`. The template keeps only the reasoning from after
  the latest user message, which is the current tool chain. Without it, every
  turn's reasoning that a client sends back stays in the prompt. pi sends all
  of it. To restore that, delete the line from the YAML and restart the unit.
- **Drafting:** `draft-coupling: on`, `draft-verify: traversal`, `draft-depth:
  adaptive` (1 to `num-speculative-tokens: 5` drafts a step) and `draft-suffix:
  on`. Upstream says none changes the output distribution. Requests at
  temperature 0 bypass coupling and the verify modes. The startup log shows what
  runs: `journalctl --user -u radiance | grep -iE 'coupled|draft depth|draft suffix'`.
- **Measured on 2.1.0:** code scores level with the FP8 build on 1.17.0 and
  about 1.8× its per-stream decode in real use
  (docs/runs/2026-11-19-radiance-210-flash-iqr-code.md).
- **Code on 2.13.0:** at `medium`, 84.0% on Polyglot, and 85.3% on LiveCodeBench
  with replies capped at 131,072 tokens (docs/runs/2026-12-29-radiance-2130-code-higher-cap.md).

### `Qwen3.8-27B`

Qwen3.8 27B as `qwen3.8-27b-iq8r-dflash.rad`: a rotated int8 trunk with an int8
DFlash2 drafter.
- **Settings:** the checkpoint's full 262,144-token window, 8 sequences, an int8
  KV cache and an 8448 MiB host tier for the prefix cache.
- **Measured on 2.1.0:** prefill 7–12% and decode 20–38% slower than MXFP4 on
  engine 1.17.0, with GSM8K level
  (docs/runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md). Code is not benched.
  2.13.0 is not measured here.

### `Qwen4-35B-A3B`

Qwen4-35B-A3B, a MoE with about 3B active parameters a token, as
`qwen4-35b-a3b-iq8r-df2.rad`: rotated int8 throughout, with a merged DFlash2
drafter. The file's name is not its repo's (`qwen4-35b-a3b-iq8r-rtn`).
- **Settings:** the model card's (16 sequences, 32 checkpoint slots), with the
  19 GiB n-gram table read from disk rather than pinned in host RAM, a
  300,000-token window in place of the card's 200,000, and a bf16 KV cache in
  place of the card's int8.
- **Memory:** the KV pool is about 1.01 million tokens
  (docs/decisions/2026-12-24-one-radiance-server.md). About 3.4 GiB of host RAM stays
  pinned (docs/runs/2026-12-04-radiance-250-qwen4-trial.md).
- **Measured on 2.6.0:** 162–351 tok/s single-stream decode with thinking off,
  about 335 tok/s combined over four streams, and prefill about 12,400 tok/s at
  41K tokens (docs/runs/2026-12-06-radiance-260-qwen4.md).
- **Code on 2.13.0:** 55.6% on Polyglot at `high`, the lowest of the four models
  tested (docs/runs/2026-12-29-radiance-2130-code-higher-cap.md).

### `NemoChonk-Nano-95B-A7B`

NemoChonk-Nano-95B-A7B (Mistral 5 Nano), a MoE with about 7B active parameters
a token, as `mistral-5-nano-iq8r-rtn.rad`: a rotated int8 trunk, the 256 routed
experts kept in their native MXFP4, and the model's own MTP draft head. The
file's repo names it Mistral 5 Nano.
- **Settings:** the model card's two-card settings, plus a 4 GiB host tier that
  keeps conversations across a swap. They include a
  1,048,576-token window, 8 sequences and the model's native FP8 KV cache.
  Drafting proposes up to 7 tokens with adaptive depth.
- **Memory:** routed experts are tiered between VRAM and a 6 GiB pinned host
  pool. The vision tower and the token embedding are kept in host RAM.
- **Pool:** one full-length (1M-token) session. Shorter sessions share it.
- **Its reasoning has no off switch.** The template takes `reasoning_effort`
  `low`, `high` or `max`, and defaults to `high`. `enable_thinking: false`,
  `none` and `minimal` all arrive as `low`, so a short reply still spends tokens
  on reasoning first.
- **Measured on 2.12.0:** prefill about 11,100–12,100 tok/s, about 1.6× flash2;
  decode 216–235 tok/s from 8K to 128K, about 20% under flash2 and qwen4 to
  64K (docs/runs/2026-12-21-radiance-2120-nano-speed.md).
- **Code on 2.13.0:** at `high`, 70.7% on Polyglot
  (docs/runs/2026-12-28-radiance-2130-glimmer-nano-code.md), and 89.1% on
  LiveCodeBench with replies capped at 131,072 tokens. `max` thinks for longer
  and scores no better there, 87.4% (docs/runs/2026-12-29-radiance-2130-code-higher-cap.md).
- **It takes images.** Send them as `image_url` parts; the vision tower runs
  from host RAM.

### `Muse-Glimmer-1.5-30B`

Meta's Muse Glimmer 1.5, dense, as `muse-glimmer-1.5-30b-iq8r-dflash.rad` (built
by 60k41p): an int8 trunk with a merged DFlash2 drafter.
- **Settings:** a 524,288-token window, 8 sequences and a bf16 KV cache.
  Drafting proposes 7 tokens a step.
- **Its chat template is a separate file,** `chat_template-fixed.jinja`, from the
  same repo. With the one inside the `.rad`, the engine refuses very long
  tool-call sessions.
- **Speed on 2.13.0:** well under Nano's for both prefill and decode
  (docs/decisions/2026-12-24-one-radiance-server.md).
- **Code on 2.13.0:** at `xhigh`, 81.3% on Polyglot, and at `medium` 74.2%, in
  about the time Nano takes at `high`
  (docs/runs/2026-12-28-radiance-2130-glimmer-nano-code.md). On LiveCodeBench,
  with replies capped at 131,072 tokens, 93.3% and 85.3%
  (docs/runs/2026-12-29-radiance-2130-code-higher-cap.md).
- **It still reasons with thinking off,** though the engine lists `none` as off.

## Thinking, and what clients may send

Thinking is controlled per request:

    "reasoning_effort": "<level>"
    "reasoning_effort": "none"                                # thinking off
    "chat_template_kwargs": {"enable_thinking": false}        # same thing

Each model's template accepts its own levels. Any other level is refused with
HTTP 400, which names the levels it accepts. Reasoning text arrives in
`message.reasoning_content`.

| Model                          | Levels                  | When a request sets none | Mapped                                   |
| ------------------------------ | ----------------------- | ------------------------ | ---------------------------------------- |
| `Qwen3.8-Flash-Next`, `Qwen3.8-27B` | `low`, `medium`, `xhigh` | `medium` (the server's)    | `high`, `max` → `xhigh`; `minimal` → `low` |
| `Qwen4-35B-A3B`                | `low`, `high`, `xhigh`  | `high` (the template's)  | `medium` → `high`; `max` → `xhigh`; `minimal` → `low` |
| `NemoChonk-Nano-95B-A7B`       | `low`, `high`, `max`    | `high` (the template's)  | thinking off → `low`; no true off        |
| `Muse-Glimmer-1.5-30B`         | `low`, `medium`, `high`, `xhigh` | `xhigh` (the template's) | `max` → `xhigh`; `minimal` → `low` |

`none` works only at the top level.
`"chat_template_kwargs": {"reasoning_effort": "none"}` is refused with HTTP 400.

Sampling: on the three Qwen models, unset fields default to temperature 0.7,
top-p 0.95 and top-k 20. Nano and Glimmer
default to what their model cards recommend: temperature 1.0, top-p 1.0 and
min-p 0.005 for Nano; temperature 1.0, top-p 0.95 and top-k 64 for Glimmer. A
request that names a field keeps its own value.

## While it runs

- **Suspend:** suspend stops the unit and wake starts it again
  (kinoite-llm-sleep). Every prefix cache is lost across that, and the first
  request loads its model.
- **Cache expiry:** a conversation no request has used for an hour leaves the
  prefix cache (`--prefix-cache-ttl`, default 3600).

## Metrics and logs

`alloy.service` (a system unit, enabled) scrapes `/metrics` every 15 s and
tails the journal, then pushes both to the nuc's collector at `http://nuc:31432`.
Nothing to start. In the nuc's Grafana:

- **Metrics:** the radiance dashboard, or `{job="radiance", instance="north"}`
  in Prometheus. `up` is 0 while the unit is stopped. The engine's series carry
  a `model_name` label.
- **Logs:** `{service_namespace="north", service_name="radiance.service"}`
  in Loki.

Check the agent:

    systemctl status alloy
    journalctl -u alloy -f
    curl -s http://127.0.0.1:12345/-/ready

## Deleting model files

The next start downloads any file that is missing, so first remove the model and
its pin from build_files/profiles/north/radiance.sh and update the box. Then:

    rm ~/.local/share/models/radiance-engine/qwen3.8-next-flash-iqr-v4.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-iq8r-dflash.rad*
    rm ~/.local/share/models/radiance-engine/qwen4-35b-a3b-iq8r-df2.rad*
    rm ~/.local/share/models/radiance-engine/mistral-5-nano-iq8r-rtn.rad*
    rm ~/.local/share/models/radiance-engine/muse-glimmer-1.5-30b-iq8r-dflash.rad*
    rm ~/.local/share/models/radiance-engine/chat_template-fixed.jinja*

These files belong to models that no longer ship, and nothing uses them (about
172 GB together):

    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-mxfp4.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-fp8.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-next-flash-fp8-iq4r-moe.rad*

## Switching back to lemonade

These cannot run at once. None is enabled, so each is a command away:

    systemctl --user stop radiance && systemctl --user start lemonade

lemonade serves `127.0.0.1:13305/api/v1` with model id `Qwen3.8-27B-Q8XL`. A
client configured for one needs its base URL and model id changed for the other.

## Updating

The engine image digest is pinned once, and each model's file revision and sha256
are pinned, in build_files/profiles/north/radiance.sh. Every model moves to a new
engine together. A new file replaces the old one in
~/.local/share/models/radiance-engine on the next start. Nothing is compiled at
start, so there is no cache to clear.
