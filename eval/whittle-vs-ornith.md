# Whittle 9B vs Ornith 9B - calendar parsing

Date: 2026-12-16 · Models: Whittle 9B, Ornith 9B · Configs: 6 · Cases: 10 · Reps: 2 · Requests: 120

## Question

Which model and reasoning setting parses calendar prompts best, and what does
the extra quality cost in speed?

## Setup

- **Models:** Whittle 9B and Ornith 9B, served locally.
- **Configs:** `whittle:off`, `whittle:low`, `whittle:medium`, `whittle:high`, `ornith:think off`, `ornith:think on`.
- **Prompt:** the same production prompt from `cal-handler.ts`.
- **Cases:** 10 calendar prompts, 2 reps each (20 requests per config).
- **Order:** shuffled.
- **Scored:** core = valid JSON + correct `start`, `end` and `allDay`; fields/7 counts correct fields out of 7.

## Results

### Speed (wall clock per request)

| config | median |
|---|---|
| `whittle:off` | 3.2 s |
| `ornith:think off` | 4.9 s |
| `ornith:think on` | 12.1 s |
| `whittle:high` | 36.7 s |
| `whittle:medium` | 40.0 s |
| `whittle:low` | 47.2 s |

### Quality (core = valid JSON + correct start, end, allDay)

| config | core | fields/7 | outcome classes |
|---|---|---|---|
| `whittle:off` | 45% | 4.65 | exact 7, minor 2, date-err 7, major 4 |
| `whittle:low` | 100% | 5.90 | exact 18, minor 2 |
| `whittle:medium` | 100% | 6.00 | exact 20 |
| `whittle:high` | 95% | 5.80 | exact 18, minor 1, date-err 1 |
| `ornith:think off` | 80% | 5.60 | exact 16, date-err 4 |
| `ornith:think on` | 100% | 6.00 | exact 20 |

## Takeaways

- `ornith:think on` is the best trade-off: 12 s median and perfect parsing.
- `whittle:medium` matches that quality but is ~3x slower; `whittle:high` (the production setting) had 2 requests over the 90 s timeout.
- With thinking off, both models lose date accuracy - worst for `whittle:off` (45%), which also invents "now" as the event time.
- Recurring bug across configs: "Friday" is computed as Saturday (weekday off-by-one).

Raw data: local run dir `20261216-210037` (`runs.jsonl`, `summary.md`, `classification.md`), not committed.
