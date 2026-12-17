# Short eval: relative-date pre-resolution (Whittle 9B, reasoning off)

Does rewriting relative dates to ISO dates before the model sees them improve
parsing at `reasoning_effort=off`, and does it cost speed?

- **Model:** local Whittle 9B via `tg_server` (`127.0.0.1:8080`), same server for both configs.
- **A (current):** `resolveRelativeDates()` + prompt, effort `off`.
- **B (baseline):** raw query + prompt, effort `off` (pre-optimization behavior).
- **Queries (9):** `zubař zítra 15:00`, `schůzka s Petrem příští úterý 10:00`,
  `dentist tomorrow 3pm`, `lunch with Anna next monday at noon`,
  `call mom next friday 18:00`, `za týden oběd 14:00`,
  `pozítří večer kino 20:00`, `standup dnes 9:30`, `za 3 dny kontrola 8:00`.
- **Scored:** valid JSON, and `start` exactly equal to the expected date/time.

## Results (2026-12-17)

| config | date correct | valid JSON | median | mean |
|---|---|---|---|---|
| A: off + date pre | **9/9** | 9/9 | 3.3 s | 4.7 s* |
| B: off, raw query | **3/9** | 9/9 | 3.8 s | 3.9 s |

\* A's first call was a 17.0 s cold start (server warm-up); the other calls
were ~3 s, the same as B.

B's misses: `zítra`, `příští úterý`, `next friday`, `za týden`, `pozítří`,
`za 3 dny` - all off by a day or more. An earlier run (before the Unicode
word-boundary fix for `pozítří`) scored A 8/9, B 5/9; B varies run to run
because off-mode sampling is non-deterministic.

## Verdict

Pre-resolution clearly wins on date quality at no measurable speed cost -
effort `off` does no reasoning either way. The model is only reliable at
relative-date math when the dates are already resolved.
