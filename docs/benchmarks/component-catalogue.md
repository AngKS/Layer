# Component catalogue: the property store's benchmarks

Plan 1 (properties) turns a node's content into a keyed store written as today's flat keys. These are the numbers that
must not move, measured before it (Task 1) and again after (Task 9). Times are in milliseconds, the median of three
runs of each suite, taking turns (`PropertyStoreBenchmarkTests`, `StoreChangeBenchmarkTests`), each with
`TEST_RUNNER_LAYER_BENCHMARK=1` and the command in the plan's Global Constraints. Each cell is p50 / p95. The range is
the spread of the three runs' p50, which the 5% budget is measured against if it is wider than 5%.

Baseline: code of 01a3027 (the branch at 6649b66 adds only the plan), the tests of Task 1, 2026-11-30 21:57 to 22:09.
The machine was shared: the 1-minute load was 17.5 to 19.8 as each run started (it was over 100 for the first attempt,
which was thrown away), and 43 to 74 as each ended, which includes the run's own build. No other `xcodebuild` ran.
The three runs' p50 values agree within 4% for most rows; the wider ones are equality (6%), the large design's text
(8%) and add (9%) and the sketched follow-ups, which are not in the table.

| Row | Baseline (01a3027 and Task 1's tests) | After plan 1 |
| --- | --- | --- |
| Node equality (capped design, 4,994 nodes, two copies) | 2.316 / 2.382 (p50 range 2.192 to 2.334, 6%) | |
| Reading every text (4,994 nodes) | 0.931 / 0.965 | |
| Opening: `TreeManifest.decode` | 62.936 / 68.202 | |
| Saving: `TreeManifest.encode` | 31.382 / 31.979 | |
| 100-node screen: move | 0.407 / 0.472 | |
| 100-node screen: resize | 0.412 / 0.443 | |
| 100-node screen: text | 0.409 / 0.478 | |
| 100-node screen: add and delete | 0.595 / 0.674 | |
| Large design: move, with the read | 0.576 / 0.647 | |
| Large design: resize, with the read | 0.785 / 0.984 | |
| Large design: text, with the read | 1.417 / 1.758 | |
| Large design: add, with the read | 1.014 / 1.257 | |
| Large design: look, with the read | 0.335 / 0.360 | |
| Large design: token, with the read | 0.179 / 0.209 | |
| Large design: title size, with the read | 4.969 / 5.250 | |
| Large design: drag frame | 0.625 / 0.679 | |
| Opening a large design (1,055 nodes): file read | 17.702 / 18.230 | |
| Opening a large design: the store's check | 4.503 / 4.624 | |
| Opening a capped design (4,994 nodes): file read | 83.099 / 84.344 | |
| Opening a capped design: the store's check | 21.110 / 22.386 | |

Notes:

- Every change's p95 is under 16 ms. The largest is the title size on the large design, 5.3 ms.
- The sweep's drag frame was p50 0.588, p95 0.598 on an earlier, quieter hour. Compare like with like: this baseline's
  p50 is 0.625 and its p95 is 0.679, six percent over the sweep's p50 on a shared machine. Plan 1's end is measured
  against this column, in the same hour.
- Equality's p50 spread (6%) is wider than the 5% budget, so its budget is the spread. The large design's text and add
  rows are wider still (8% and 9%).
