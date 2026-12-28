# HandoffGuard phase 2: fewer silent misses

Software tested on made-up handovers. **This is not clinical accuracy.** No doctor
used it, wrote any of the text or judged which mistakes matter.

## In short

One run on 450 sealed handovers, the same ones for the old code (`7ec2d31`) and the
new (`480766c`):

| | Before | After |
|---|---|---|
| Critical mistakes missed in silence | **18 of 451** (4.0%, 95% CI 2.5–6.2) | **0 of 451** (0.0–0.8) |
| Critical mistakes caught or prevented | 314 of 451 | 384 of 451 |
| Critical mistakes only held as "Not checked" | 119 | 67 |
| Correct handovers with a false alert | 67 of 150 (44.7%, 36.9–52.7) | 7 of 150 (4.7%, 2.3–9.3) |
| Typed lines the checker could read (coverage) | 2,677 of 6,438 (41.6%) | 3,971 of 6,438 (61.7%) |
| Lines passed as fine that were wrong | 18 of 2,200 | 0 of 3,616 |

Zero here means none in this set, not that it can't happen. Without the app's draft
there was still 1 silent miss.

These figures can't be compared with phase 1's 35 of 307: the handovers are
different, and the old code did better on these.

## What changed

**A typed line now passes only if every telling word in it was read.** Before, a line
passed if any rule recognised part of it: "Hb is down (25.5 g/dL)" passed on the
number, though the Hb wasn't falling. Now leftover words are named, as in *Not checked:
“haemolysed”*, and the next doctor sees "Not checked" on that line.

Also checked now:

- **Who:** the wrong sex, and the wrong side of the body. Another patient's name, bed or
  number, and the wrong age, were checked already; more ways of writing an age are read.
- **Jobs:** the wrong time or owner, and done, sent or not done said in other words.
- **Plans:** a planned item said to be stopped or not needed.
- **Results:** a wrong direction ("rising" when it fell), value-first wording ("5.9
  for the K"), a previous value quoted after the new one, and more short names.

"Not on the job list" and "nothing shows this was done" now appear only when a line
matches no job at all. They were behind most of the false alerts.

## Sealed test, in full

450 handovers: 150 correct, 150 with one mistake, 150 with three. 451 critical
mistakes and 149 minor. *Prevented* means the draft already holds what the chart
holds. That is how the app is built, not something it detected, so typed lines are
also shown alone.

| Critical mistakes | Prevented | Caught | Held | Silent |
|---|---|---|---|---|
| Draft and checker, before | 111 | 203 | 119 | **18** |
| Draft and checker, after | 111 | 273 | 67 | **0** |
| On typed lines only (340), before | | 203 | 119 | **18** (5.3%, 3.4–8.2) |
| On typed lines only (340), after | | 273 | 67 | **0** (0.0–1.1) |
| No draft, before | | 313 | 118 | **20** |
| No draft, after | | 383 | 67 | **1** |

| | Before | After |
|---|---|---|
| Minor mistakes: prevented, caught, held, silent | 67, 20, 62, 0 | 67, 82, 0, 0 |
| Correct handovers with a false alert, no draft | 130 of 150 | 88 of 150 (58.7%) |
| False alerts across all 450, with draft / without | 264 / 862 | 12 / 298 |
| Lines held on a correct handover, of about 14.5 | 8.7 | 5.7 |
| Coverage leaving out 900 chat lines nothing could check | 2,677 of 5,538 | 3,971 of 5,538 |
| Time per check, test computer | 5.5 ms | 6.2 ms |

11 of the 12 remaining false alerts say "a result has come in for…", which was true
of the made-up chart but wasn't a planted mistake. They are still counted.

**Held, not caught.** The doctor is told the line wasn't checked, not that it is
wrong: all 34 wrong plans, 12 of 27 wrong directions, 8 of 14 wrong severities, 6 of
25 wrong units, 4 of 23 wrong values, 3 of 31 invented results.

**Something got worse.** Correct lines saying a job was sent passed less often: 145
of 327, from 237. They are held, not flagged wrongly.

### Development against test

| After | Development (tuned on) | Sealed test |
|---|---|---|
| Silent critical | 0 of 490 | 0 of 451 |
| Correct handovers with a false alert | 5 of 150 | 7 of 150 |
| Coverage | 82.5% | **61.7%** |

Coverage fell by 21 points on new wording. Expect it to fall again on real writing.
The safety figures held because unread words are held, not because they were
understood.

## The four phase 1 sets

All were seen before, so this only shows nothing broke. Critical mistakes caught or
prevented with the new code: 302 of 304, 308 of 308, 307 of 307 and 307 of 307. The
other 2 are held. No false alerts on 400 correct handovers with the draft. Without
it, 43 of 100 in the last set still get one.

## Scanning

Reading accuracy is **unchanged**, and no new accuracy claim is made. The reader read
its longest lines twice, once to see which way up the page was. It now keeps the first
reading. On 24 pages (12 development, 12 already seen) the output was
byte-for-byte the same, and a page took about 3.0 s instead of 3.3 s, and 3.5 s
instead of 3.6 s. Those are single runs on a shared computer, so take 4–8% as rough.

Turning on ONNX Runtime's memory arena saved more time but raised peak memory from
699 to 924 MB, so it stays off. **A full page on a phone is still untimed.**

## Tests of the app

On the final code: `flutter test` 166 passed, 4 skipped (the real scan reader and
speech models, which need files that aren't in the repository). The scan reader's test
was then run with its engine and passed. `flutter analyze` finds nothing. Phase 1
ended at 157 passed, 4 skipped.

The handover was opened in the running app, inside the test harness, from Ward, Today
and Toolkit. From Ward it was drafted, edited, closed, reopened, confirmed, handed over
and accepted, and the "Not checked" marks were seen on both the giver's and the
receiver's screens.

## Limits

- **One author.** The same AI wrote the phrases and the rules. The phrases were
  written before it opened the checker's code in this phase, and it couldn't see
  which were in the test, but it had seen them all.
- Development and test phrases are combined by the same program, which makes the test
  easier than someone else's writing would be. One of 337 test phrases is also in
  development.
- The chart is always right in these tests. In use it won't be.
- About 40% of typed lines are held. Whether doctors read that mark or learn to
  ignore it hasn't been studied.
- No physical phone was used. This environment can't run an Android emulator (no
  `/dev/kvm`), so the phase 2 screens were checked by tests that drive the real app,
  not on a device. iOS has never been built or run.
- The sealed set is now open. It can't be used again as unseen evidence.

## Next gate

Don't tune further on these sets. Before any trial:

1. **Someone else writes the test.** At least 3 clinicians write about 150 handovers
   for made-up patients, without seeing the app, and agree which mistakes are
   critical. Seal it, then run this code once. Go on only if the upper end of the 95%
   interval for silent critical mistakes is under 2% and under 10% of correct
   handovers get a false alert. (These limits are proposals for clinicians to change.)
2. **Time a full-page scan on a real mid-range Android phone**, with printed made-up
   sheets.

## Run it again

```sh
cd research/handoffguard/phase2
python3 seal.py open "$(cat SALT.txt)" dev_bank.json test_bank.json   # must print SEAL.txt's hashes
cd ../../..
BANK=$PWD/research/handoffguard/phase2/test_bank.json OUT=out.json \
  flutter test research/handoffguard/phase2/bench_test.dart
```

For the old figures, check out `7ec2d31` and copy this folder into it. The plan
written beforehand is in [PROTOCOL.md](PROTOCOL.md). Every handover is in `results/`.

| Commit | What it holds |
|---|---|
| `14501d0` | Benchmark and hashes, before any rule changed |
| `480766c` | Checker frozen |
| `23637ba` | The only test run, salt and test bank published |
