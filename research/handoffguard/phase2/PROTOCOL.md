# Phase 2 handover benchmark: protocol

Written and committed before any rule was changed, and before the author opened
`checker.dart` or `claims.dart` in this phase. All records are invented. This
measures software on made-up text. It is not evidence of clinical accuracy.

## Frozen

`SEAL.txt` holds hashes of the phrase pool, the development bank, the test bank and
the salt that split them. The salt and test bank are kept outside the repository
until the final run, and then published so the hashes can be checked with
`seal.py open`.

- Tuning may read and run `dev_bank.json`, and the four exposed phase 1 sets as
  regression tests. Nothing else.
- Before the final run, the test bank may only be used with `DRY=1`, which makes
  cases and scores nothing.
- The final run happens once: phase 1 code (`7ec2d31`) and the phase 2 commit, on
  the same 450 test handovers (150 correct, 150 with one mistake, 150 with three).
- If a fault in the benchmark itself is found afterwards, both the first figures and
  the reason are kept.

## What is reported

For each mistake: *prevented* (the draft already holds what the chart holds),
*caught* (an alert on it), *held* (its line is marked not checked) or *silent*.
Prevented mistakes are a property of the design, so mistakes on typed lines are also
reported alone.

1. Silent critical mistakes, all and on typed lines.
2. Critical mistakes caught, and held.
3. Correct handovers with any false alert.
4. Coverage: share of typed lines checked at all. And of lines passed without a
   mark, how many were wrong.

Aims for the test bank: fewer silent critical mistakes than phase 1, false alerts on
under 20% of correct handovers, and higher coverage. Whatever comes out is reported.

## Limits of the independence

- The pool and the rules have one author, an AI. The author wrote the pool, so has
  seen every phrase, but not which ones are in the test bank.
- Development and test phrases come from the same pool and are combined by the same
  program, so this is an easier test than another person's wording would be.
- The phase 2 checker is not the first thing this author has been told about: the
  phase 1 write-up, with its list of faults, was read first.
