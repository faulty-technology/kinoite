---
type: Run
date: 2026-12-29
subject: "radiance 2.13.0 code benches: Flash Next and Qwen4 at the card's sampling, and LiveCodeBench's unanswered problems rerun at a 131,072-token cap"
harness: "Off-repo, on the box, in ~/bench/code. qwen-rec.sh (2026-12-28) runs Polyglot and LiveCodeBench as nano-glimmer-code.sh does. cap-rerun.sh (12-28/29) reruns the LiveCodeBench problems whose answer held no code; LCB_IDS and LCB_LOG are local patches to lcb_runner. Raw: {qwen-rec,cap-rerun}.log, aider/tmp.benchmarks/*--polyglot-{flash2,qwen4}-rec, LiveCodeBench/output/{qwen38-flash2-rec,nano-max-131k,flash2-131k,nano-high-131k,glimmer-131k}, LiveCodeBench/cap131k/*.jsonl (length and text of each rerun answer)"
box: kinoite-north
---

# radiance 2.13.0 code benches: Flash Next, Qwen4 and a higher cap

## What was measured

Same benches and box as
[2026-12-28-radiance-2130-glimmer-nano-code](2026-12-28-radiance-2130-glimmer-nano-code.md),
whose LiveCodeBench scores this run supersedes.

- **Flash Next at `medium` and Qwen4 at `high`,** their defaults on this server, at temperature 1.0
  and top-p 0.95. Qwen4's LiveCodeBench run was stopped partway and has no score.
- **A higher cap.** At 40,960 tokens a reply, many answers were cut off while still thinking. Each
  LiveCodeBench problem that returned no code was run once more at 131,072 tokens. The sampling and
  thinking level were unchanged. Flash Next ran 4 at a time, the others 8.

Glimmer's rerun used the shipped drafter depth of 7 and the fixed chat template; its first run used
depth 15 and the template inside the `.rad`.

## Numbers

LiveCodeBench, of 341. The 65,536 column counts a rerun answer only if it fitted in that many
tokens, which is pi's limit for Nano and Glimmer.

| | cap 40,960 | cap 65,536 | cap 131,072 | hard, of 152 | reruns solved |
|---|---|---|---|---|---|
| Glimmer `xhigh` | 304 = 89.1% | 311 = 91.2% | 318 = 93.3% | 137 | 14 of 17 |
| Nano `high` | 284 = 83.3% | 298 = 87.4% | 304 = 89.1% | 130 | 20 of 27 |
| Nano `max` | 241 = 70.7% | 277 = 81.2% | 298 = 87.4% | 125 | 57 of 74 |
| Flash Next `medium` | 253 = 74.2% | 277 = 81.2% | 291 = 85.3% | 118 | 38 of 52 |
| Glimmer `medium` | 291 = 85.3% | 291 | 291 | 112 | none to rerun |

Of the 170 rerun answers, 16 still hit the new cap: 9 Nano `max`, 4 Nano `high`, 2 Flash Next and
1 Glimmer.

Polyglot, 225 exercises, 40,960-token cap:

| | first try | two tries | seconds per exercise |
|---|---|---|---|
| Flash Next `medium` | 46.7% | 189 = 84.0% | 61.3 |
| Qwen4 `high` | 19.6% | 125 = 55.6% | 167.4 |

McNemar exact, paired by problem (right only on the first / only on the second), LiveCodeBench at
131,072:

| | | |
|---|---|---|
| Glimmer `xhigh` against Nano `high` | 16 / 2 | p = 0.001 |
| Glimmer `xhigh` against Flash Next | 30 / 3 | p < 0.001 |
| Nano `high` against Nano `max` | 17 / 11 | p = 0.345 |
| Nano `high` against Glimmer `medium` | 30 / 17 | p = 0.079 |
| Nano `high` against Flash Next | 30 / 17 | p = 0.079 |
| Glimmer `medium` against Flash Next | 24 / 24 | p = 1.000 |

Polyglot, Flash Next against:

| | | |
|---|---|---|
| Glimmer `xhigh` | 20 / 14 | p = 0.392 |
| Glimmer `medium` | 34 / 12 | p = 0.002 |
| Nano `high` | 42 / 12 | p < 0.001 |

## What it means

- The 40,960 cap understated every model that thinks for long, Nano `max` and Flash Next most.
- Glimmer at `xhigh` still leads LiveCodeBench. Nano at `high` is second, not separable from
  Glimmer `medium` or Flash Next.
- Nano gains nothing from `max` over `high`.
- Flash Next is level with Glimmer `xhigh` on Polyglot, and ahead of the other two.
- Qwen4 trails all of them on Polyglot.

## Limits

- The reruns are a second attempt, which favours the models with the most of them. Of the 129
  solved, 33 came in under the old cap.
- One sample per problem otherwise.
- Polyglot was not rerun. Nano `max` hit its cap on 19 exercises, the other Glimmer and Nano arms on
  one each.
