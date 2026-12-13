---
type: Overview
---

# kinoite — what's where, and what's open

Disposable and assumed stale. When this conflicts with a file in `docs/runs/`,
the run file is right and this one gets fixed.

Three bootc images from one tree: `kinoite` (laptop), `kinoite-north` (AMD
9900X, dual Radeon AI PRO R9700 / gfx1201, gaming + local LLM) and
`kinoite-nuc` (Intel NUC12, headless fedora-bootc running k3s; apps come from a
separate Flux GitOps repo, see
[decisions/2026-10-03-nuc-k3s-flux.md]).

## Map

    docs/reference/     gpu-topology, gpu-sysfs, sensors
    docs/how-to/        vllm, lemonade, llamafactory, radiance  <- these SHIP to /usr/share/kinoite
                        benchmark-engines, measure-gpu-idle, stream-with-sunshine,
                        fix-build-key-drift, maintain-okf-bundle
    docs/explanation/   engine-choice, quant-selection, llama-cpp-tensor-split,
                        vllm-decode-budget, gpu-power-and-fans, sunshine-capture,
                        quadlets-and-selinux, suspend-and-wake
    docs/runs/          append-only measurements, dated
    docs/decisions/     append-only, alternatives rejected
    okf/                OKF v0.2 pointer bundle over the above (agent entry point;
                        maintain per how-to/maintain-okf-bundle)

Start at `docs/explanation/engine-choice.md` for the LLM stack, or
`docs/reference/gpu-topology.md` for hardware.

## Current state of the LLM stack

Four stacks, none enabled, all hand-started. They cannot run at once — each
wants most of both cards.

    lemonade    :13305   llama.cpp GGUF, the decode path
    vLLM        :8000    + Open WebUI :3000, the OpenAI surface
    LLaMA-Factory :7860  + Jupyter :8889, the only one that trains
    radiance    :8005    the radiance engine: Qwen3.8 27B or Flash Next, or Qwen4-35B-A3B

lemonade ships Q6_K seeds with MTP and `-sm tensor` on the seven Qwen3.8-27B
recipes (four stock Unsloth, three DavidAU `-Turbo` uncensored fine-tune), plus
Meta's Muse Glimmer 30B at UD-Q8_K_XL with a DFlash drafter and `-sm tensor`,
loaded and benchmarked here [runs/2026-09-14-muse-glimmer-q8xl-load.md].
All seven Qwen3.8 recipes sit at ctx 262,144, the checkpoint's native window;
they were at half of it until 2026-09-18. Q8XL is the only one with slots: four,
sharing that pool, because lemonade otherwise passes `--parallel 1` and
serializes every concurrent sub-agent request
[runs/2026-09-18-lemonade-parallel-slots.md]. A slot is sized by live
conversations, not simultaneous ones
[decisions/2026-09-19-four-slots-and-a-client-concurrency-cap.md]. That decision
counted three — core agent, one subagent, advisor-M — plus one of handover
headroom. advisor-M has since been defaulted off client-side, so a session holds
two, and four covers two concurrent light sessions instead. Same count, and the
handover headroom argument is unchanged; the third-conversation half of it no
longer applies. It was 4, then 2, then 3 over 2026-09-18/19
[decisions/2026-09-18-three-slots-on-q8xl.md].
That decision paired four slots with a client cap of 1 simultaneous subagent.
The client now points at radiance and caps at 4, so pointing it back at
lemonade needs the cap back at 1.
vLLM ships FP8, MTP k=4, prefix caching on, strict tool calling off.

radiance ships StillDeadcode's standalone radiance engine 1.17.0, on trial since
2026-10-18 [decisions/2026-10-18-radiance-engine-over-vllm-radiance.md]. It
serves the same AMD Quark MXFP4 weights as the patched-vLLM stack it replaced
(vllm-radiance `dfdfa38`), at TP2, 262,144 tokens, 8 sequences, fp8 KV, with
`--checkpoint-slots auto` and an 8 GiB host prefix-cache tier. Against the old
stack in one window [runs/2026-10-18-radiance-engine-181.md]:
- Cold prefill is 17–24% slower at every depth, the same as on 1.3.0.
- Decode after a prefix hit is 4–23% faster.
- Follow-up turns keep DFlash2 drafting with stock settings, at 104–249 tok/s.
  1.3.0's 8-slot default dropped them to 50–78
  [runs/2026-10-08-radiance-engine-v1-vs-vllm-radiance.md].
- Quality is equal: GSM8K at 150K was 478 against 480 of 500.
- It starts in about 20 s.

1.17.0 against those 1.8.1 numbers, at a 235 W cap against 250 W
[runs/2026-11-07-radiance-1170-fp8-vs-mxfp4.md]:
- Cold prefill is 3–11% faster.
- Decode after a hit is 1–22% faster, and short-prompt decode 4–10% faster.
- GSM8K at 150K is 480 against 478 of 500, with 99.2% agreement.
- The KV pool holds 1,375,232 tokens, which is 5.2 full-length sessions.

The pool still has to stay big: it is the prefix cache that holds a session's
conversations [decisions/2026-09-25-radiance-back-to-full-cards.md].

`radiance-fp8` is a second unit with the same engine, flags, port and model id,
serving StillDeadcode's FP8 build (`qwen3.8-27b-fp8.rad`, 31 GB) for a quality
A/B. The units conflict. Against MXFP4 on 1.17.0, in one window:
- Decode after a hit is 17–36% slower, and short-prompt decode 28–38% slower.
  Prefill is 2–5% slower.
- The KV pool is 1,025,408 tokens.
- GSM8K at 150K is 477 against 480 of 500, p = 0.581
  [runs/2026-11-07-radiance-1170-fp8-vs-mxfp4.md].
- On code with thinking on, the two score the same. Aider Polyglot after two
  tries is 67.6% against 66.2%, and LiveCodeBench pass@1 is 66.0% against
  64.2%. FP8's Polyglot first try is better, 29.8% against 22.2% (p = 0.008),
  and its LiveCodeBench run took 2 h 42 min against 1 h 52 min
  [runs/2026-11-07-radiance-1170-code-fp8-vs-mxfp4.md].

`radiance-flash` is a third unit on the same engine, port and model id, serving
Qwen3.8 Flash Next from StillDeadcode's 122 GB `.rad` with its model card's
flags. Against
both 27B builds on 1.17.0 [runs/2026-11-08-radiance-1170-flash-next.md]:
- It writes better code: Aider Polyglot 87.6% against 66–68% after two tries,
  and LiveCodeBench 68.6% against 64–66%, all of that gap on hard problems.
- Single-stream decode is level with MXFP4 at 190–202 tok/s from 8K to 128K, and
  prefill is 1.4–2.1× faster.
- With 3–9 long decodes at once each stream drops to 50–60 tok/s, about half
  MXFP4's combined throughput.
- It serves 200K, and pins 12 GiB of host RAM for experts.

`radiance-qwen4` serves Qwen4-35B-A3B (IQ8R with a DFlash2 drafter) on radiance
2.9.0, on the same port under its own model id, `Qwen4-35B-A3B`. It sets no default effort, so its template's own
`high` applies, and it maps `medium` to `high`. Reading the n-gram table from disk is as fast
as pinning it [runs/2026-12-04-radiance-250-qwen4-trial.md]. A short trial on 2026-12-06
measured 162–351 tok/s single-stream, about 335 tok/s combined over four streams and a
2.08M-token KV pool at int8 KV; a decode step takes 25% longer than on 2.5.0, which is the price of 2.6.0's
fix for greedy output under drafting [runs/2026-12-06-radiance-260-qwen4.md]. 2.9.0 is
unmeasured here. The unit now runs a bf16 KV cache rather than the card's int8, which roughly
halves the pool; its size and speed there are unmeasured.

north's local `/etc/kinoite/gpu-tune.conf` sets `POWER_CAP_W=235` and a
`FAN_CURVE`, overriding the shipped defaults; both 11-07 runs were at 235 W.

GPU tuning is `kinoite-gpu-tune.service`: a 250 W cap per card at boot, with
`VOLTAGE_OFFSET_MV` and `FAN_CURVE` knobs shipped unset because the OverDrive
table does not survive an idle cycle. The cap number is a choice, not a
measurement [decisions/2026-09-15-gpu-power-cap-250w.md]. `lactd` ships
disabled.

## Open

### GPU tuning — `amdgpu.sh`, `tuning.sh`

- [ ] **Decide whether an undervolt is worth maintaining at all.** No longer
      blocked, but wiped on every idle cycle, so keeping one means re-running
      `kinoite-gpu-tune apply` once a loaded model pins the cards awake. If it
      earns its keep, tune per card (start -50 mV, step -25 mV under sustained
      load until unstable, back off one step; two dies may differ) and load-test
      before baking a default.
- [ ] **Fan curve is available but unused.** Wiped on every idle cycle and
      bounded below by the 30% firmware floor, so it can only shape ramp-up on an
      already-awake card. Worth a curve only if the cards sit awake and audible
      under sustained load.
- [x] **Removed `/etc/lact/config.yaml`.** Carried stale `power_cap: 210`
      and `voltage_offset: -70` from earlier hand-tuning. `lactd` is disabled,
      so it was inert, but it was a latent conflict.
- [x] **Three PCH temp channels read 0°C.** PCH_CHIP_CPU_MAX_TEMP, PCH_CHIP_TEMP
      and PCH_CPU_TEMP — the nct6799 driver recognizes the NCT6701D but doesn't
      populate those three. Driver quirk, not a sensor-gap; no asus-ec-sensors
      entry needed (nct6799 handles the Super I/O directly). Documented in
      [reference/sensors.md] along with the other harmless quirks (AUXTIN3 at
      -61°C, AUXTIN4 ALARM).
- [x] `acpi_enforce_resources=lax` never landed and nct6799 works anyway.
      Removed from `motherboard.sh` — the karg and `modules-load.d` force-load
      were dead weight. Rechecked on Fedora 44 kernel: full sensors output with
      neither aid. If a future kernel regresses, both can return.

### lemonade — `lemonade.sh`

- [ ] Narrow `container_use_devices` to a CIL module granting only
      `container_domain → hsa_device_t:chr_file map`.
- [ ] `-sm tensor` is NOT baked on Qwen3.6-27B, Qwen3.6-35B-A3B or
      Qwen3-Coder-30B. None has been loaded here, and the architecture gate's
      failure mode is a hard load failure. Load each once before baking.
- [ ] **Two of the three `-Turbo` recipes have never been loaded.** Added
      2026-09-10. `-sm tensor` and the `medium` reasoning pin are baked on the
      strength of the GGUF headers matching the stock Qwen3.8 seeds exactly —
      architecture `qwen35`, 866 tensors, 65 blocks, embedded `blk.64.nextn.*`
      head. Turbo-Q8 has since been loaded at ctx 262144 and served with both
      flags [runs/2026-09-18-lemonade-parallel-slots.md], which clears the
      architecture gate for that tensor layout; `-Turbo` and `-Turbo-Fast` are
      still untested.
- [ ] **MTP acceptance on the `-Turbo` seeds is unmeasured.** Upstream says to
      fall back to the plain non-MTP builds if acceptance drops below ~50%, and
      ships them; nothing here has checked which side of that line this box is
      on. `bench.py` against `-Turbo` vs `-Turbo-Fast` would settle it.
- [ ] **The other six Qwen3.8 recipes still ship one slot.** Only Q8XL was
      measured and baked [runs/2026-09-18-lemonade-parallel-slots.md]. The same
      two flags apply to any of them, but each costs the VRAM of its own pool and
      none has been loaded with slots here.
- [ ] **Four slots is fitted to the current client, not a swept optimum.**
      Two live conversations per session plus handover headroom, or two light
      sessions at once
      [decisions/2026-09-19-four-slots-and-a-client-concurrency-cap.md]; a wider
      fan-out, or lifting the client's concurrency cap, needs a wider setting.
      Slot counts were never swept against each other, and the 262,144 pool was
      sized to clear this box's p90 prompt depth with the VRAM left over, not to
      a measured knee. The pool still cannot hold the observed 565K peak of
      concurrent demand, and two ~170K sessions collide at any slot count.
- [ ] **The servers are tuned against one client's settings.** lemonade's
      `--parallel 4` assumes `subagent` runs one at a time, and the client
      currently runs four against radiance. Those, and advisor-M's default, live
      in `~/.pi/agent/extensions/` on the laptop — off-repo, so nothing here
      notices if they change. They are not unversioned: `~/.pi/agent` is its own
      git repo, and `models.json` (base URLs, model ids, sampling, thinking
      maps) is tracked there as of 2026-09-20, with a pre-commit hook keeping
      real credentials in the gitignored `auth.json`. Two repos that have to
      move together and nothing enforces it.
- [ ] **Cache hits were counted without weighting by similarity.** llama.cpp
      selects a slot by LCP above a 0.100 threshold, so a request reusing 12% of
      its prefix logs as a hit and reprocesses the rest. Every slot-count
      measurement on 2026-09-18/19 counted those as hits; 28% of "hits" in one
      boot were below 0.6. The relative comparisons between configurations hold,
      the absolute miss rates understate.
- [ ] **Muse Glimmer is benchmarked, not evaluated.** Output quality against the
      Qwen3.8 Q8XL daily driver is untested. Only `--spec-draft-n-max 15` was
      run, and decode was measured on raw llama-server at ctx 98304 rather than
      through lemonade at the shipped 131072.
      [runs/2026-09-14-muse-glimmer-q8xl-load.md]

### radiance — `radiance.sh`

- [ ] **The engine switch is a trial, judged by real use.** No real-use
      measurement backs it yet. The bench opens every section with a cold
      prompt, which favours the old stack, and real use is mostly prefix hits
      [runs/2026-10-18-radiance-engine-181.md]. Check the engine's own
      `/metrics` after a few sessions: the prefix hit rate,
      `radiance:prefix_hit_cut_tokens_total`, and checkpoint
      `store_full` evictions. `auto` holds the snapshot store to 50 slots on
      this box's 59 GiB, below the 64 that fixed turns on 10-08. Revert the
      commit if it feels worse.
- [ ] **Which model is the default: Flash Next, FP8 or MXFP4.** Flash Next
      wins on code by a wide margin and matches single-stream speed. On 1.17.0
      it halves throughput under parallel subagents and needs host RAM
      [runs/2026-11-08-radiance-1170-flash-next.md]; on 2.1.0 multi-stream
      decode is about 1.6× faster and more host RAM stays free
      [runs/2026-11-19-radiance-210-flash-iqr-code.md]. FP8 and MXFP4 are level on
      code [runs/2026-11-07-radiance-1170-code-fp8-vs-mxfp4.md]. Judge by real
      agentic sessions. `radiance-flash` ships the model card's flags; untried
      are `--tp-wire exact`, a prefix-cache host tier and `--expert-pin-top`.
- [ ] **Whether `radiance-flash2` replaces `radiance-flash`.** Flash IQR-V4
      ships on 2.9.0 beside the 1.17.0 units, and all six conflict, so either
      Flash can be switched to. 2.2.0 and 2.9.0 are unmeasured here; upstream's
      2.2.0 notes claim 8–11% faster decode steps for this file at TP 2 on two R9700s. On
      2.1.0, on code it was level with 1.17.0 Flash:
      Polyglot 85.8% against 87.6% (p = 0.48), LiveCodeBench 72.1% against
      68.6% (p = 0.10). It decodes faster: in real use about 1.8× per stream and
      about 2× with two or more requests running, with mean request time 13.8 s
      against 21.3 s. Time to first token is 2.38 s against 1.96 s, and its KV
      pool is 387,428 tokens, about a third of 1.17.0's
      [runs/2026-11-19-radiance-210-flash-iqr-code.md]. On the 27B, 2.1.0's IQR
      files were slower than 1.17.0 MXFP4 and level on GSM8K
      [runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md]. Each code arm ran
      once; GSM8K and code at depth are unmeasured on flash2.
- [ ] **Whether `preserve_thinking: false` limits Flash's made-up opening
      past 100K.** Both Flash units sometimes write a stock opening into their
      reasoning: "the user hasn't asked anything, the last message was just
      system instructions". The text appears in none of pi's messages, and it
      almost always comes right after an ordinary tool result. It shows up from
      the start of a session and gets more frequent past about 100K. The dense
      27B has not shown it. `radiance-flash2` sets `preserve_thinking: false`,
      which does not stop the opening but keeps earlier copies out of the
      prompt. The cost is that the model also loses its earlier reasoning
      whenever pi delivers a background-job notice, because the template treats
      that notice as the latest user message. Observed in two pi sessions, not
      measured. Judge it on whether the output degrades, not on whether the
      opening appears.

### vLLM — `vllm.sh`

- [ ] **radiance-vllm-mxfp4 quality is measured on arithmetic only — but at
      depth, and tightly.** GSM8K 500q paired at ~150K: 96.00% against the Q8XL
      daily driver's 95.00%, p = 0.18, agreement 98.2%, 95% CI on the difference
      [−0.17, +2.17] points — so radiance is not worse by more than ~0.2 points
      [runs/2026-09-20-radiance-vs-q8xl-quality-at-depth.md]. Prose, code,
      multi-turn tool use and thinking-on are all still unchecked, and that is
      what a daily driver is judged on. Same limit on the fp8-KV question at
      depth: 91.60% fp8 against 90.40% bf16, p = 0.3075, acceptance flat at
      6.08 vs 6.04 [runs/2026-09-19-radiance-depth-and-fp8-kv-quality.md].
- [x] **Every GSM8K number measured here under a 512-token cap understates the
      engine.** Raising the cap to 1024 was worth +6.80 points to Q8XL and +4.40
      to radiance, and it cost the arms asymmetrically — Q8XL writes longer
      solutions, so it collided with the cap more often, which manufactured an
      apparently significant p = 0.006 radiance win that vanished at 1024
      [runs/2026-09-20-radiance-vs-q8xl-quality-at-depth.md]. The 09-15 pair's
      conclusion still holds; its absolute numbers are low by ~5–7 points.
- [x] **radiance holds its flat slope to real operating depth.** The 09-15 series
      stopped at 69,751; extended to 169,251 it does not inflect but flattens —
      0.053 ms/1K to 70K, then 0.035 — and still decodes 146 tok/s at 170K
      [runs/2026-09-19-radiance-depth-and-fp8-kv-quality.md]. What bf16 KV would
      cost radiance in decode is still unmeasured; only its pool cost is known.
- [x] **Concurrency at depth on radiance is free but not faster.** Wall clock
      scales linearly with N at 45K and 150K per stream — speedup 0.99–1.02x,
      zero preemptions, up to 6x150K = 900K against the 943,581-token pool
      [runs/2026-09-20-radiance-concurrency-at-depth.md]. The work is
      prefill-bound and prefill is compute-bound, so one stream already saturates
      the cards; the 09-15 short-prompt figure (778 tok/s aggregate) is decode
      batching, a different regime. So a client cap sized for lemonade's
      eviction-and-reprocess does not transfer; against radiance a higher cap
      buys latency shape and shallow tasks, not faster deep fan-out. The sweep
      seeded every prompt fresh, so it could not see prefix retention between
      turns, and that is what the pool turned out to be for
      [runs/2026-09-25-radiance-057-real-use-prefix-cache.md]. Mixed depths and
      prefix sharing between subagents are the other cases it could not see.
- [x] **fp8 KV costs 9x the depth slope on the shipped `TRITON_ATTN`, and that
      is the backend's fault, not the dtype's.** It halves KV density exactly and
      admits 262,144, so the 09-18 "context rules vLLM out" verdict does not
      stand [runs/2026-09-19-vllm-fp8-kv-dtype-depth.md]; but on `TRITON_ATTN` it
      costs 7.795 ms/1K against 0.868. `ROCM_AITER_UNIFIED_ATTN` runs the same
      fp8 KV at **0.8013**, better than `TRITON_ATTN` does at bf16, and overtakes
      it between 69,751 and 149,739 tokens — past which this box operates
      [runs/2026-09-19-vllm-fp8-kv-attention-backend.md].
- [ ] **AITER + fp8 KV is the first measured improvement on the shipped vLLM
      launcher at operating depth, and it is not adoptable yet.** 1.86x the KV
      pool and 2.7% cheaper per pass at 169,251 tokens, from the same memory. It
      cannot run bf16 on gfx1201 at all (Triton kernel wants 65,792 B of LDS
      against 65,536). Before it could ship: **output quality under fp8 KV on
      that backend is entirely unmeasured** — the fp8/bf16 quality pair was run
      on radiance's R4D, not this — plus concurrency, tool calling, and any
      repeat or soak. One run per arm
      [runs/2026-09-19-vllm-fp8-kv-attention-backend.md]. Below ~133K the shipped
      configuration is still better, so adopting it would be a depth-dependent
      trade, not a straight win.
- [x] **DFlash2 drafter vs KV-cache group padding — triggered on radiance, and
      mitigated there.** Not on the shipped vLLM, whose 1-layer MTP head keeps
      the buckets at 48/17 and the waste at 6.25%. radiance runs a multi-layer
      DFlash2 drafter, logs 60.00% from the same three padding layers, and ships
      the least-wasteful-group-size patch this repo had only heard about:
      `kv cache groups: size 8, 9 groups (upstream would pick size 5)`
      [runs/2026-09-19-radiance-depth-and-fp8-kv-quality.md]. See
      [explanation/vllm-kv-cache-padding.md], which also now covers why fp8 KV
      does not double a hybrid model's pool.
- [x] Cheap side-lead on the ~15 ms:
      [ROCm#6347](https://github.com/ROCm/ROCm/issues/6347). Ruled out — six
      fresh spawns all clustered at 24.50–24.53 tok/s, one band.
      [runs/2026-09-03-rocmsidelead.md].
- [x] ~3% may be sitting in `--no-async-scheduling`. Measured — costs nothing
      at k=4 (the 08-22 figure was the drafter-batch flag, not async scheduling).
      Flag removed from the launcher for cleanliness.
      [runs/2026-09-03-async-scheduling.md].

### Stack consolidation onto llama.cpp — scoped, not started

The decode case is made and the tool-calling gate is cleared, so what is left is
everything that is not decode.

- [ ] **The OpenAI surface**, which is not a one-line move. vLLM is `:8000/v1`,
      model id `Qwen/Qwen3.8-27B-FP8`, and a POD member — Open WebUI reaches it
      pod-locally and `BindsTo=north-llm-pod.service`. lemonade is
      `:13305/api/v1`, model ids `user.<name>`, standalone. Consolidation changes
      every agent config, Open WebUI's connection, and the pod topology. The
      sleep/wake hook already handles both, so that part is free.
- [ ] **Pick a (concurrency, per-stream context) point up front.** llama.cpp
      divides `-c` across `-np N` fixed slots — measured, `-c 196608 -np 4` gives
      `n_ctx_slot = 49152` — while vLLM has no such coupling. See
      `docs/explanation/engine-choice.md`.
- [ ] **Quality is a change nobody has measured.** vLLM runs FP8 (27.8 GB);
      lemonade's fast seed is IQ4_XS (14.0 GB). Decide deliberately.

### Cross-cutting, never measured

- [ ] **Quality A/B between FP8, Q8_K_XL and IQ4_XS.** Bits-per-weight is not an
      output-quality metric, and every throughput table in this repo is silent on
      it.
- [ ] **Tool-call correctness A/B between the two engines.** That lemonade
      returns a well-formed `tool_calls` shape is measured; that it does so more
      *reliably* than vLLM is not.
- [ ] **RCCL.** Every `-sm tensor` figure is a floor. Cost and bounded payoff:
      `docs/explanation/llama-cpp-tensor-split.md`.
- [ ] **Prefix caching overrides an upstream experimental gate** for hybrid
      models. Correctness spot-checks passed 2026-08-22; no quality A/B on versus
      off has been run.

### LLaMA-Factory — `llamafactory.sh`

Nothing here has been trained yet. Verified under the previous trainer and
carried over unchanged — do not re-derive.

- [ ] **Does a QLoRA run actually complete on gfx1201?** Nothing has been trained
      on this box.
- [ ] **What does a 4B QLoRA cost in VRAM, and is one card enough?**
- [ ] **Does full-precision LoRA hit the rocBLAS Tensile GEMM crash here?** A
      published R9700 report says yes; untested here, hence the QLoRA default.
- [ ] **Is `/workspace/data` seeding correct in practice?**
- [ ] **Multi-GPU training is untested and unsupported by choice.**
- [x] **`Restart=on-failure` vs the vLLM lesson.** Settled: `on-failure` is
      correct here. Unlike vLLM (whose engine death exits cleanly and needs
      `always` to recover), a training crash has no silent-success failure mode
      and should not resurrect itself in a loop while you read the traceback.
- [ ] First project idea: bash command risk scoring.

### Gaming

- [x] **3DMark stalls once the benchmark starts, cause unknown.** Resolved —
      Proton-GE baked into the image was the fix. Hardware monitoring must still
      be disabled in 3DMark's settings (SystemInfo is Wine-incompatible regardless
      of Proton version). 32-bit Vulkan is fine and Vulkan picks an R9700, not the
      iGPU.

### NUC server — `profiles/nuc/`

- [x] **Installed and booted 2026-10-03.** Signed origin confirmed, and the
      single k3s node `nuc` reports Ready. GuC and HuC load, with HuC
      authenticated, and `/dev/dri/renderD128` is present. The node is on the
      tailnet as `nuc`.
- [x] **Weekly auto-update works.** Sunday 04:00 EDT with no jitter. The NUC
      pulled the new signed image, rebooted, and everything (mounts, k3s, Flux,
      the GPU plugin, Velero) came back on its own. The update unit shows
      "Failed (signal)" every week because `--apply` reboots it mid-run;
      that's cosmetic [runs/2026-10-11-nuc-first-auto-update-and-weekly.md].
- [x] **NFS mounts.** Unraid `arrdata` mounts at `/var/mnt/unraid/media`
      (read-only) and `appdata` at `/var/mnt/unraid/fast` (rw), over the tailnet
      (`100.77.22.80`), NFSv4.2, ordered after `tailscale-online.target`. k3s is a
      second client of these exports — writable data on the dedicated `k8s` share,
      media ro on `arrdata`; Unraid sees the NUC tailnet IP for both
      [runs/2026-10-06-nuc-nfs-over-tailnet.md]
      [decisions/2026-10-06-nfs-over-tailnet.md]. With NFS down, k3s still
      comes up (+~30 s boot, +~30 s shutdown)
      [runs/2026-10-06-nuc-boot-with-nfs-down.md]. Still untested: Unraid's
      NFS on the tailnet after an Unraid reboot.
- [ ] **The Unraid mounts wait for the NFS port at boot.** On one boot they timed out
      30 s after `tailscale-online.target`, while the server was up
      [runs/2026-11-14-nuc-nfs-boot-race.md]. `kinoite-nfs-wait.service` now holds
      them until 100.77.22.80:2049 answers, for up to 90 s. Unverified on the NUC.
- [x] **Failed NFS mounts retry themselves.** `kinoite-nfs-retry.timer`
      starts any failed mount every 5 min. After an outage spanning a boot,
      the media paths came back with no operator action
      [runs/2026-10-06-nuc-nfs-retry-timer.md].
- [x] **Flux installed.** v2.9.6, reconciling the private repo
      `faulty-technology/homelab` at `clusters/nuc`, authenticating as GitHub
      App `faulty-technology-flux` [runs/2026-10-04-nuc-flux-github-app.md]
      [decisions/2026-10-04-flux-github-app-over-deploy-key.md]. Runbook:
      [how-to/bootstrap-flux-on-nuc.md]. To add a private repo, install the App
      on it.
- [x] **SOPS secrets.** One age key; Flux decrypts with `flux-system/sops-age`;
      `clusters/nuc/sops-canary.yaml` decrypts to its known value
      [runs/2026-10-04-nuc-sops-age.md]
      [decisions/2026-10-04-sops-age-for-flux-secrets.md]. Runbook:
      [how-to/manage-secrets-with-sops-on-nuc.md].
- [x] **Intel GPU device plugin.** v0.37.1 via Flux, `-shared-dev-num=4
      -bypath=none`. It needs the `k3s_device_plugin` SELinux module in the
      image, because k3s's kubelet is `container_runtime_t`, not `kubelet_t`.
      A test pod gets `card1` and `renderD128` as `container_t`
      [runs/2026-10-04-nuc-intel-gpu-plugin.md]. VA-API/QSV inside a pod is
      still unproven.
- [x] **One-command rebuild.** `homelab/scripts/bootstrap.sh --reinstall`
      rebuilt Flux, both secrets (from 1Password), the sync, the SOPS canary
      and the GPU plugin in 39 s [runs/2026-10-04-nuc-bootstrap-script.md].
      `--refresh-kubeconfig` and a true first boot are still untested.
- [x] **Backups.** Velero v1.18.4 sends every namespace's volumes (kopia) to
      B2: daily 02:30 kept 14d, weekly kept 90d. A delete-and-restore drill
      brought a volume back byte-identical, with SQLite integrity `ok`. It
      needs `privilegedFsBackup` on this SELinux host
      [runs/2026-10-07-nuc-velero-restore-drill.md]
      [decisions/2026-10-07-velero-to-b2.md]. Runbook:
      [how-to/back-up-and-restore-nuc.md]. Daily (02:30) and weekly (Sun 03:00) EDT
      backups both run and complete
      [runs/2026-10-08-nuc-velero-first-scheduled-daily.md]
      [runs/2026-10-11-nuc-first-auto-update-and-weekly.md]. Unverified: a
      real app's backup. `flux-system` is
      excluded from the schedules (rebuilt from git).
- [ ] **k3s local-path leaks volumes on delete under SELinux**
      ([k3s#14508](https://github.com/k3s-io/k3s/issues/14508)). The fix
      (#14740) is merged to `main` but not yet backported. When a 1.36.x
      release includes it, bump `K3S_VERSION` in `profiles/nuc/k3s.sh`, then
      delete namespace `backup-drill` to prove it. Until then, clean up by
      hand [how-to/back-up-and-restore-nuc.md].
- [ ] **Disk size on reinstall.** The ISO install created a 70G root; it was
      grown to 474G by hand [runs/2026-10-07-nuc-velero-restore-drill.md].
      The `config.toml` fix for a whole-disk install is untested.
- [ ] **No apps deployed through Flux yet.** When they land, set each app's
      own DB backup to daily.
- [ ] **I225-V link drops** are a known igc issue on some revisions. Nothing is
      baked for them; add `pcie_aspm=off` or disable EEE only if drops are seen.
- [ ] **nuc's Alloy Quadlet ships its journal.** `systemctl status alloy` on the
      nuc, and `{service_namespace="nuc"}` in Loki shows `k3s.service`. Unverified:
      that the collector NodePort answers on `127.0.0.1:31432`. After that, strip
      the journal and `privileged` from homelab's Alloy DaemonSet
      [decisions/2026-11-14-nuc-journal-alloy-quadlet.md].

### Sunshine

- [ ] **Drop the dummy plug.** Three untested approaches in
      `docs/explanation/sunshine-capture.md`; `video=` in `kargs.d` is preferred.

### Unverified

- [ ] **north's host + GPU gauges reach Prometheus.** After the image carrying
      `host.alloy` and `kinoite-gpu-metrics.timer` is deployed: `up{job="node",instance="north"}`
      is 1, `north_gpu_awake` exists for both R9700s, and a suspended card has no
      `north_gpu_temp_celsius` series [decisions/2026-11-14-north-host-metrics-alloy-unix-exporter.md].
- [ ] **nuc's iGPU freq gauges reach Prometheus.** After the image carrying
      `kinoite-igpu-metrics.timer` and the node-exporter textfile args are deployed:
      `nuc_igpu_cur_freq_mhz` is present.
- [ ] **north's nct6799 is not probing (2026-11-14).** The module exists
      (`/lib/modules/7.3.3-200.fc44.x86_64/kernel/drivers/hwmon/nct6775.ko.xz`) but is not
      loaded; `/sys/class/hwmon` holds amdgpu/k10temp/spd5118/asus/nvme/r8169 and no nct6799,
      although [reference/sensors.md](reference/sensors.md) describes it as working out of the
      box. Motherboard fan-RPM panels show "no data" until this is fixed.
- [x] **north's Alloy agent works on north (2026-11-14).** The system container
      reads the user journals: `radiance-fp8.service`, `pipewire.service` and
      the `plasma-*` units are in Loki. `nuc` resolves inside it. With radiance
      running, `up{job="radiance", instance="north"}` is 1 and 42 of the 44
      metric names the dashboard queries are present
      [decisions/2026-11-14-north-telemetry-alloy-otlp.md]. The other two,
      `radiance:draft_depth_adaptive` and `radiance:draft_verify_depth_total`,
      are absent, so their two panels are empty. Unverified: that radiance
      only exports them with adaptive draft depth on.
- [x] Fedora ships `/dev/kfd` world-accessible (`SUBSYSTEM=="kfd", GROUP="render",
      MODE="0666"` in systemd-udev's `50-udev-default.rules`). The custom udev
      rule is already removed from `amdgpu.sh` — it was a net loss, tightening
      the base 0666 then handing access back only to the seated user.
