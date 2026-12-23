---
type: How-To
title: "kinoite-north: radiance engine units (rootless Quadlet)"
description: "Four rootless Quadlet units on StillDeadcode's radiance engine 2.13.0 (C++/HIP, no vLLM), one port, one at a time: radiance-flash2 (Qwen3.8 Flash Next as IQR-V4), radiance-iq8 (Qwen3.8 27B as IQ8R), radiance-qwen4 (Qwen4-35B-A3B as IQ8R) and radiance-nano (NemoChonk-Nano-95B-A7B as IQ8R with MXFP4 experts). Ship at /etc/containers/systemd/users/radiance-{flash2,iq8,qwen4,nano}.container, not enabled."
---

# kinoite-north: radiance engine units (rootless Quadlet)

> Paths beginning `docs/` are in the source repo, not on this machine. The
> runbooks beside this one (`vllm.md`, `lemonade.md`, `llamafactory.md`,
> `radiance.md`) are here in `/usr/share/kinoite/`.

Four units serve models on StillDeadcode's radiance engine (C++/HIP, no vLLM),
all on port 8005 and all on the same pinned engine, radiance 2.13.0:

| Unit              | Model                                      | Model id                 | First download |
| ----------------- | ------------------------------------------ | ------------------------ | -------------- |
| `radiance-flash2` | Qwen3.8 Flash Next, 177B MoE, IQR-V4       | `Qwen3.8`                | 122 GB         |
| `radiance-iq8`    | Qwen3.8 27B, IQ8R                          | `Qwen3.8`                | 31 GB          |
| `radiance-qwen4`  | Qwen4-35B-A3B, MoE, IQ8R                   | `Qwen4-35B-A3B`          | 58 GB          |
| `radiance-nano`   | NemoChonk-Nano-95B-A7B, MoE, IQ8R + MXFP4  | `NemoChonk-Nano-95B-A7B` | 59 GB          |

None is enabled. Each takes both cards whole, so they conflict with one another
and with the other stacks: starting one stops whichever radiance unit is running.

    systemctl --user stop north-llm-pod lemonade llamafactory   # free the GPUs FIRST
    systemctl --user start radiance-flash2                      # or another unit
    journalctl --user -u radiance-flash2 -f
    curl -s http://127.0.0.1:8005/health

Run `systemctl --user daemon-reload` first after an OS update.

## The API

The OpenAI API is at `http://127.0.0.1:8005/v1`, loopback only and
unauthenticated. An `Authorization` header is accepted and ignored. A request
must name the running unit's model id. Both Qwen3.8 units answer as `Qwen3.8`,
so a client switches between them by starting the other unit.

The engine also serves `/v1/messages` (Anthropic), `/metrics`, `/stats`,
`/sessions` (what the prefix cache holds) and `/diagnostics` (every option, where
its value came from, and what on this box costs speed).

## The first start downloads the model

1. Pulls the pinned image if it is not already here.
2. `kinoite-radiance-prepare` downloads the unit's pinned `.rad` file into
   ~/.local/share/models/radiance-engine and checks its sha256. A later start
   skips both. The 122 GB file takes about 45 minutes, plus about a minute for
   the checksum.
3. Loads the model.

The unit allows two hours for all of it. Each unit's file sits beside the
others'.

## Each unit's settings

Each unit reads one YAML file, `/etc/radiance/<unit>.yaml`, mounted into the
container. To try a change, edit that file and restart the unit. An OS update
replaces it.

The engine prints the KV pool at start:

    journalctl --user -u radiance-flash2 | grep 'kv: the pool'

### `radiance-flash2`

Qwen3.8 Flash Next, the 177B MoE, as `qwen3.8-next-flash-iqr-v4.rad`: IQR-V4
experts, MTP drafting.
- **It needs host RAM.** The routed experts don't fit both cards. A 12 GiB pool
  of them stays pinned in host memory, and there is a 4 GiB host tier for the
  prefix cache. Pinned memory can't be swapped. Don't start it mid-game.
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
  runs: `journalctl --user -u radiance-flash2 | grep -iE 'coupled|draft depth|draft suffix'`.
- **Measured on 2.1.0:** code scores level with the FP8 build on 1.17.0 and
  about 1.8× its per-stream decode in real use
  (docs/runs/2026-11-19-radiance-210-flash-iqr-code.md). 2.13.0 is not measured
  here.

### `radiance-iq8`

Qwen3.8 27B as `qwen3.8-27b-iq8r-dflash.rad`: a rotated int8 trunk with an int8
DFlash2 drafter.
- **Settings:** the checkpoint's full 262,144-token window, 8 sequences, an int8
  KV cache and an 8448 MiB host tier for the prefix cache.
- **Measured on 2.1.0:** prefill 7–12% and decode 20–38% slower than MXFP4 on
  engine 1.17.0, with GSM8K level
  (docs/runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md). Code is not benched.
  2.13.0 is not measured here.

### `radiance-qwen4`

Qwen4-35B-A3B, a MoE with about 3B active parameters a token, as
`qwen4-35b-a3b-iq8r-df2.rad`: rotated int8 throughout, with a merged DFlash2
drafter. The file's name is not its repo's (`qwen4-35b-a3b-iq8r-rtn`); the unit
passes both.
- **Settings:** the model card's (16 sequences, 32 checkpoint slots), with the
  19 GiB n-gram table read from disk rather than pinned in host RAM, a
  300,000-token window in place of the card's 200,000, and a bf16 KV cache in
  place of the card's int8.
- **Memory:** with the card's int8 KV cache the pool was about two million
  tokens (2,075,820 at a 200,000-token window,
  docs/runs/2026-12-06-radiance-260-qwen4.md). bf16 costs twice the bytes a
  token, so expect about half that (unmeasured). About 3.4 GiB of host RAM stays
  pinned (docs/runs/2026-12-04-radiance-250-qwen4-trial.md).
- **Measured on 2.6.0:** 162–351 tok/s single-stream decode with thinking off,
  about 335 tok/s combined over four streams, and prefill about 12,400 tok/s at
  41K tokens (docs/runs/2026-12-06-radiance-260-qwen4.md). 2.13.0 is not
  measured here.

### `radiance-nano`

NemoChonk-Nano-95B-A7B (Mistral 5 Nano), a MoE with about 7B active parameters
a token, as `mistral-5-nano-iq8r-rtn.rad`: a rotated int8 trunk, the 256 routed
experts kept in their native MXFP4, and the model's own MTP draft head. The
file's repo names it Mistral 5 Nano.
- **Settings:** the model card's two-card settings, unchanged. They include a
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
  64K (docs/runs/2026-12-21-radiance-2120-nano-speed.md). Quality and code are
  not measured here.
- **It takes images.** Send them as `image_url` parts; the vision tower runs
  from host RAM.

## Thinking, and what clients may send

Thinking is controlled per request:

    "reasoning_effort": "<level>"
    "reasoning_effort": "none"                                # thinking off
    "chat_template_kwargs": {"enable_thinking": false}        # same thing

Each model's template accepts its own levels. Any other level is refused with
HTTP 400, which names the levels it accepts. Reasoning text arrives in
`message.reasoning_content`.

| Unit                           | Levels                  | When a request sets none | Mapped                                   |
| ------------------------------ | ----------------------- | ------------------------ | ---------------------------------------- |
| `radiance-flash2`, `radiance-iq8` | `low`, `medium`, `xhigh` | `medium` (the unit's)    | `high`, `max` → `xhigh`; `minimal` → `low` |
| `radiance-qwen4`               | `low`, `high`, `xhigh`  | `high` (the template's)  | `medium` → `high`; `max` → `xhigh`; `minimal` → `low` |
| `radiance-nano`                | `low`, `high`, `max`    | `high` (the template's)  | thinking off → `low`; no true off        |

`none` works only at the top level.
`"chat_template_kwargs": {"reasoning_effort": "none"}` is refused with HTTP 400.

Sampling: on the three Qwen units, unset fields default to temperature 0.7,
top-p 0.95 and top-k 20. On `radiance-nano` they default to temperature 1.0,
top-p 1.0 and min-p 0.005, as Mistral's model card recommends. A request that names a field keeps its own value. `curl -s
127.0.0.1:8005/server_info` lists every effective default under
`request_defaults`.

## While it runs

- **Suspend:** suspend stops the running unit and wake starts it again
  (kinoite-llm-sleep). The prefix cache is lost across that.
- **Cache expiry:** a conversation no request has used for an hour leaves the
  prefix cache (`--prefix-cache-ttl`, default 3600).

## Metrics and logs

`alloy.service` (a system unit, enabled) scrapes `/metrics` every 15 s and
tails the journal, then pushes both to the nuc's collector at `http://nuc:31432`.
Nothing to start. In the nuc's Grafana:

- **Metrics:** the radiance dashboard, or `{job="radiance", instance="north"}`
  in Prometheus. `up` is 0 while no radiance unit runs. The series carry no
  unit label: every unit is `job="radiance"`, so tell them apart by time, or by
  `radiance:kv_cache_max_tokens`, which differs per unit.
- **Logs:** `{service_namespace="north", service_name="radiance-flash2.service"}`
  in Loki, with the unit's name in place of `radiance-flash2`.

Check the agent:

    systemctl status alloy
    journalctl -u alloy -f
    curl -s http://127.0.0.1:12345/-/ready

## Deleting model files

Delete a unit's file once you're done with it:

    rm ~/.local/share/models/radiance-engine/qwen3.8-next-flash-iqr-v4.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-iq8r-dflash.rad*
    rm ~/.local/share/models/radiance-engine/qwen4-35b-a3b-iq8r-df2.rad*
    rm ~/.local/share/models/radiance-engine/mistral-5-nano-iq8r-rtn.rad*

These files belong to units that no longer ship, and nothing uses them (about
172 GB together):

    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-mxfp4.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-27b-fp8.rad*
    rm ~/.local/share/models/radiance-engine/qwen3.8-next-flash-fp8-iq4r-moe.rad*

## Switching back to lemonade

These cannot run at once. None is enabled, so each is a command away:

    systemctl --user stop radiance-flash2 radiance-iq8 radiance-qwen4 radiance-nano && systemctl --user start lemonade

lemonade serves `127.0.0.1:13305/api/v1` with model id `Qwen3.8-27B-Q8XL`. A
client configured for one needs its base URL and model id changed for the other.

## Updating

The engine image digest is pinned once, and each unit's file revision and sha256
are pinned, in build_files/profiles/north/radiance.sh. Every unit moves to a new
engine together. A new file replaces the old one in
~/.local/share/models/radiance-engine on the next start. Nothing is compiled at
start, so there is no cache to clear.
