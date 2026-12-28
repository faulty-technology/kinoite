---
type: Run
date: 2026-12-28
subject: "radiance 2.13.0 code benches: Glimmer 1.5 and Nano at two thinking levels each, and Glimmer's drafter depth"
harness: "Off-repo, on the box. ~/bench/code/nano-glimmer-code.sh (the *-rec arms, 2026-12-24 and 12-27) and effort-bench.sh (12-28), which call Polyglot and LiveCodeBench as code-bench.sh does; ~/bench/radeng/draft-test.sh with draft-client.py (12-27/28). Raw: ~/bench/code/{code-bench-ng,effort-bench}.log, aider/tmp.benchmarks/*--polyglot-{nano-rec,glimmer-rec,glimmer-med,nano-max}, LiveCodeBench/output/{nemochonk-nano,muse-glimmer-15}{,-med,-max}, ~/bench/radeng/draft-test.{log,jsonl}"
box: kinoite-north
---

# radiance 2.13.0 code benches: Glimmer 1.5 and Nano, and Glimmer's drafter depth

## What was measured

Both R9700s at 235 W, radiance 2.13.0, the shipped settings of the day.

- **Code:** Polyglot (225 exercises, two tries, 8 threads) and LiveCodeBench (341 problems, one
  answer each, 8 at a time). Each model ran at its template's default level (Glimmer `xhigh`, Nano
  `high`) and at one other. Temperature 1.0, with the model card's other sampling. Replies were
  capped at 40,960 tokens.
- **Drafter:** Glimmer at depth 3, 7, 15 (what `auto` resolves to) and off, on a throwaway server,
  in the order 3, 7, 15, off, off, 15, 7, 3. Eight short prompts at 1 and 4 clients, sixteen at 8,
  and two prompts of 400,000 characters (roughly 100K tokens), at `medium`.

Glimmer ran the code benches at depth 15, with the chat template inside its `.rad`.

## Numbers

| | Glimmer `xhigh` | Glimmer `medium` | Nano `high` | Nano `max` |
|---|---|---|---|---|
| LiveCodeBench | 304 = 89.1% | 291 = 85.3% | 284 = 83.3% | 241 = 70.7% |
| easy / medium / hard (84 / 105 / 152) | 83 / 98 / 123 | 83 / 96 / 112 | 82 / 92 / 110 | 81 / 88 / 72 |
| no code returned | 17 | 0 | 27 | 74 |
| wall | 2 h 38 min | 1 h 2 min | 1 h 16 min | 2 h 14 min |
| Polyglot, first try | 82 = 36.4% | 60 = 26.7% | 66 = 29.3% | 66 = 29.3% |
| Polyglot, two tries | 183 = 81.3% | 167 = 74.2% | 159 = 70.7% | 167 = 74.2% |
| seconds per exercise | 415.6 | 123.5 | 121.1 | 258.8 |

McNemar exact, paired by problem (right only on the first / only on the second):

| | LiveCodeBench | Polyglot |
|---|---|---|
| Glimmer `xhigh` against Nano `high` | 23 / 3, p < 0.001 | 35 / 11, p = 0.001 |
| Glimmer `xhigh` against `medium` | 26 / 13, p = 0.053 | 25 / 9, p = 0.009 |
| Glimmer `medium` against Nano `high` | 28 / 21, p = 0.392 | 28 / 20, p = 0.312 |
| Nano `high` against `max` | 48 / 5, p < 0.001 | 13 / 21, p = 0.229 |

Glimmer's drafter, tok/s, mean of two starts. The first three columns are total throughput; the
last is the decode rate of one request.

| depth | 1 client | 4 clients | 8 clients | long prompt | drafts accepted, 8 clients |
|---|---|---|---|---|---|
| off | 41 | 145 | 278 | 39 | — |
| 3 | 90 | 291 | 490 | 85 | 51–53% |
| 7 | 111 | 277 | 461 | 99 | 31–32% |
| 15 | 108 | 250 | 394 | 92 | 16% |

## What it means

- Glimmer at `xhigh` is the strongest coder of the four and the slowest.
- Glimmer at `medium` and Nano at `high` are not separable on either bench, and take about the same
  time.
- Nano at `max` does worse on LiveCodeBench under this cap. Without a cap it is not measured.
- Depth 7 is the best all-round drafter setting: ahead of 15 at 4 and 8 clients, about level at one.

## Limits

- One sample per problem at temperature 1.0.
- A drive dropout on 2026-12-25 lost the first Glimmer `xhigh` LiveCodeBench run; the figure is a
  full rerun on 12-27.
- At least 11 Glimmer `xhigh` Polyglot requests hit aider's 600 s timeout, which adds to its time.
- A small stub check ran on the box during the first depth-7 start.
- The code scores in earlier runs used temperature 0, so they do not compare directly.
