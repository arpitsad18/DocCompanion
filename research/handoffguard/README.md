# HandoffGuard: what was tested

Everything here is software tested on made-up data. **Nobody used it.** The
numbers say what the program catches or misreads, not what a doctor would notice,
do, or ignore, and not whether patients would be safer.

**Phase 2 changed the checker.** Its results on new sealed handovers are in
[phase2](phase2/README.md). Everything below is phase 1, before that change.

## In short

- On handovers in wording the checker had **never met**, it caught or prevented
  **203 of 307** critical mistakes. Another 69 were on lines marked "not checked".
  **35 were missed in silence**, and 69 of 100 correct handovers got a false alert.
- On sheets in layouts it had never met, **3 of 640** printed results in the first
  unseen set were ready to file with a lost decimal point. That was fixed. In the
  second unseen set it was **0 of 506**, but **1 of 31** handwritten numbers was
  taken for print.
- Every fault found was then fixed. The figures after fixing look far better, and
  are **not** evidence of how it does on something new.

## 1. Handover checking

`sim/handover_sim_test.dart` makes a chart and a typed handover from a seed, then
puts in 0, 1 or 3 mistakes from 15 kinds: something left out, out of date, wrong
value, wrong unit, wrong patient, called done when it wasn't, and so on. Which kinds
are critical was fixed before the first run. 300 handovers per set.

| Design | What it stands for |
|---|---|
| Checklist | A paper I-PASS card: is there something under each heading? |
| Worklist | The app's draft with checking off. What the chart has can't be left out, and old items are marked. Wrong lines typed on top stay wrong |
| Checker only | Typed handover, no draft |
| Full | The draft, with typed lines on top, checked |

People, diagnoses, tests, jobs and every phrase differ between sets. Rules were
written on the first. Each later set was run **once** after the code was committed,
then its faults were fixed before the next set was written.

### First runs: critical mistakes caught or prevented

| Set | Checklist | Worklist | Checker only | Full | Correct handovers with a false alert (full) |
|---|---|---|---|---|---|
| Held-out 1 (`held`) | 24/308 | 114/308 | 301/308 | 301/308 | 42/100 |
| Held-out 2 (`fresh`) | 10/307 | 82/307 | 258/307 | 262/307 | 89/100 |
| **Held-out 3 (`last`)** | **19/307** | **105/307** | **210/307** | **203/307** | **69/100** |

The third row is the one to quote. Its wording is the least like what the rules were
written for. The checklist finds little because it only sees an empty heading.

After fixing, on the same sets: 308/308, 307/307 and 257/307, no false alerts with
the draft, and no silent misses. These sets had been seen by then.

### Reading this fairly

- "Worklist" and "full" stop every omission **by construction**: the draft holds what
  the chart holds. That is a property of the design, not a finding. It fails if the
  chart itself is wrong or incomplete, which was not simulated.
- "Not checked" is a blunt mark. In the last set it lands on 6 to 7 of about 12 typed
  lines, so on its own it isn't much of a warning.
- In use, most lines come from the draft. These handovers are typed in full, which is
  the hardest case for the checker and not the usual one.
- One author wrote the rules and all the phrases. Real doctors will write things
  neither set has.
- About 4 ms for each check on the test computer.

### Faults it found

A wrong typed line hid behind a right drafted one. Surnames ending in an accented
letter were never recognised as another patient. "2.0 (H)" was read as two hours, so
the app questioned its own INR line. "[x]" wasn't read as done. A job named in a line
counted as checked even when what the line said about it wasn't understood. Each has
a test in `test/ward_test.dart`.

## 2. Reading photographed sheets

`ocr/make_sheets.py` draws lab reports and history sheets, then photographs them
badly: tilt, shadow, blur, noise, turned pages. 96 pages per set: 72 lab, 24 history.
No layout, print font, handwriting font or name is shared between sets. Traps are
mixed in: handwriting, crossed-out values, "<" values, missing units, comments
instead of numbers, tests the app doesn't keep and, in the last set, a column of
previous results.

*Right* is ready to file with the printed value, unit and test. *Held* is kept back
for a person. *Missed* isn't shown as that test. *Wrong* is ready to file and wrong.

### First runs

| | Development (tuned on) | Held-out 1 | Held-out 2 |
|---|---|---|---|
| Printed results | 585 right, 52 held | 556 right, 74 held, 7 missed, **3 wrong** | 215 right, 278 held, 13 missed, **0 wrong** |
| Handwritten results | 29 held | 28 held | 30 held, **1 taken for print** |
| Crossed out, "<", no unit, comment | 120 held | 116 held, 2 missed | 102 held, 12 missed |
| Beside a previous result | | | 154 held |
| Tests the app doesn't keep | 144 listed | 101 listed, 43 not | 144 listed |
| Name | 96 right | 95 right, 1 wrong ¹ | 72 right, 24 missed |
| Record number | 96 right | 95 right, 1 missed | 94 right, 1 held, **1 wrong** |
| Date of birth | 96 right | 89 right, 7 missed | 92 right, 4 missed |
| Collection time | 96 right | 88 right, 8 missed | 93 right, 3 missed |
| Printed history parts | 101 right, 30 held | 38 right, 42 held, 34 missed, **10 wrong** ³ | 50 right, 71 held, 2 missed, **4 wrong** |
| Handwritten history parts | 43 held | 42 held, 8 missed | 47 held, **2 taken for print** |
| Typical time per page ² | 4.0 s | 3.5 s | 4.0 s |

¹ The saved first-run file says 25 wrong. 24 were printed in capitals and read
correctly; the scorer was comparing case. It no longer does, and the app never did.
² One processor thread on the test computer, not a phone.
³ And one part left blank on the sheet was given the text of the next one.

**The wrong ones.** The three wrong results were a dropped decimal point (1.9 read as
19), given with full confidence. A number without a point is now held wherever that
test or its printed range uses decimals. The history faults were mostly a heading the
app doesn't know running into the part above it, so "Social Hx" landed under
allergies. An unknown heading now ends the part.

After fixing, no set has a wrong result, a wrong history part or handwriting taken
for print: 541, 519 and 414 printed results right, with 96, 114 and 89 held. More is
held on the first two sets than before, on purpose. One name is still wrong.

### Choosing the engine

36 development lab pages, upright, one thread, raw reading before the app's own
checks (`ocr/compare_engines.py`):

| Engine | Values | Less-than values | Units | Ranges | Names | Record numbers | Seconds a page |
|---|---|---|---|---|---|---|---|
| **PP-OCRv6 small** | 413/413 | 11/11 | 451/452 | 470/470 | 36/36 | 36/36 | 5.7 |
| PP-OCRv4 | 413/413 | 10/11 | 394/452 | 466/470 | | | 4 |
| PP-OCRv3 English | 413/413 | 9/11 | 431/452 | 469/470 | | 35/36 | 5.8 |
| Tesseract 5.3.4 | 295/413 | | 33/452 | 380/470 | 33/36 | 30/36 | 0.8 |

PP-OCRv6 small was chosen (Apache 2.0). It runs on the ONNX Runtime already in the
app for speech. Google ML Kit was **not** tested: it is closed source and
can't run in this environment. Tesseract was run with its defaults and might
do better with tuning.

## 3. The app itself

Every test in `test/` passes (see the main README). They cover, for this part:

- **Interruption and rollback:** an upgrade that fails part-way, an import with one
  bad row, a takeover stopped half-way, and leaving a draft in the middle. Each
  leaves things as they were, or carries on.
- **Security:** the new code has no network, plain-file, log or clipboard calls
  (checked from the source). Backups are encrypted, and a wrong key opens nothing.
- **Accessibility:** tap targets, labels, contrast in light and dark, and every
  screen at 1.6 times text size on a small phone.

**On an Android emulator**, release build, airplane mode on:

- 0.2.0 installed over 0.1.0 and opened the old encrypted data. Three-day-old
  plans, jobs, results and a consult were shown as old or with no date.
- A drafted handover and a typed line survived the app being force-stopped, twice.
- A job typed on one line was understood: patient, time, owner and awaited result.
- An unsaved scan stayed open behind the lock screen while it was being read.
- No patient text was found in the phone's log.
- A small made-up sheet was read by the installed app with no network. The patient,
  number and time were right; two printed values were saved; "<5" and a handwritten
  value were held back. It took over ten minutes, because the emulator has no fast
  vector instructions.
- The new results reached the ward list and the open draft, which then flagged an old
  creatinine still quoted in a consult.
- A handover to nobody was refused. With two of three patients taken over, only those
  two patients' jobs had moved, and the handover could be carried on.
- **Not finished:** a full-page scan, stopped after about 17 minutes. Speed on a
  phone is unknown.

Using it there also found faults the tests had missed, now fixed and tested: a
screen reader was given a whole patient as one text box on the takeover page; a
button was cut short; a heading said "new today" above older results; and accepting a
patient didn't acknowledge a job already waiting for that doctor.

## Limits

- Made-up sheets, drawn by a program. No real report, camera, ward light, crease or
  hospital template has been tried.
- "Unseen" means unseen by the rules, not by their author.
- History sheets have only one layout in each set, so those figures are thin.
- Handwriting fonts are neater and more regular than handwriting.
- Speed was measured on a computer, and in a software emulator, not on a phone.
- Reference ranges are the app's own and haven't had clinical review.
- No clinician judged which mistakes are critical.
- Several people using the app, and a list that changes hands, weren't simulated.

## Run it again

```sh
# Handovers. SPLIT is dev, held, fresh or last. Add V=1 to see each miss.
SPLIT=last OUT=out.json flutter test research/handoffguard/sim/handover_sim_test.dart

# Sheets. Needs numpy, opencv-python-headless and pillow, and the fonts named at
# the top of make_sheets.py (all under open licences, from Debian and @fontsource).
python -I research/handoffguard/ocr/make_sheets.py SHEETS --fonts FONTS
export DC_ORT=/path/to/libonnxruntime.so   # from the sherpa_onnx package
dart run research/handoffguard/ocr/read_sheets.dart SHEETS/fresh READ/fresh 0 1 1
dart run research/handoffguard/ocr/score_sheets.dart SHEETS/fresh READ/fresh out.json
```

To get a first run rather than a later one, check out the commit before it.

| Commit | What it holds |
|---|---|
| `c64388f` | Reader frozen, before held-out sheets |
| `686ac8c` | Checker frozen, before held-out handovers |
| `b3111c5` | First held-out runs, both |
| `d8007e6` | Both frozen again, before set 2 |
| `c0f6095` | Handovers, set 2, first run |
| `87e2dcf` | Sheets, set 2, first run. Checker frozen, before set 3 |
| `e9d4b6d` | Handovers, set 3, only run |
| `b7d0737` | Everything fixed. Files ending `after_fixes` |

`results/` has every page and every handover, not just totals. `ocr_dev_score.json`
and `sim_dev.json` are from the final code, so they differ from the development
column above, which is how things stood when the reader was first frozen.
