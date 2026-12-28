# Draft protocol: handover with HandoffGuard or paper, in simulation

**Draft. Not submitted, approved or registered.** It needs a clinical lead, a
statistician and an ethics committee before anyone is approached. No real patients
or patient data are involved.

## Question

When residents take over a simulated ward, does preparing the handover with the
app leave fewer critical discrepancies than a paper I-PASS sheet, without taking
longer?

## Design

Randomised two-period, two-sequence crossover, with raters blinded to the method.

| | Period 1 | Period 2 |
|---|---|---|
| Sequence A | App, case set 1 or 2 | Paper, the other set |
| Sequence B | Paper, case set 1 or 2 | App, the other set |

- Method order and case set are both balanced. Randomisation in permuted blocks,
  stratified by year of training, prepared by someone who enrols nobody.
- At least a week between periods, and different patients each time, to limit
  carry-over. Order and case set go into the analysis.
- The app is always compared with paper I-PASS, not with no structure.

## People

Residents and interns who hand over as part of their work. Left out: anyone who
built the app or wrote the cases. Taking part is voluntary, unknown to supervisors,
and has no bearing on assessment. Written consent.

## Cases

Two sets of six made-up patients, matched for difficulty by two clinicians who
don't rate. Each set has a chart, a stream of events during a 40-minute "shift"
(results, calls, jobs done and not done) and a fixed list of facts that must be
handed over. Discrepancies are planted: a stale result, a changed plan, a job sent
but not back, an unanswered consult, an allergy, a similar name. Cases are written
by clinicians and kept from the developers.

## Procedure

1. 15 minutes of training on **both** methods, with a practice patient.
2. Shift, then preparing the handover, then giving it to a trained standard
   receiver, on audio.
3. The receiver answers fixed questions on each patient.
4. Usability questionnaire (System Usability Scale) and workload (NASA-TLX).

Interruptions happen at set times in both arms.

## Outcomes

**Main:** critical discrepancies per patient between the handover as received and
the fixed list. Critical means it could plausibly change care overnight, and is
decided for every fact before enrolment.

**Others:** all discrepancies by kind; time to prepare and to give; receiver's
score; usability and workload; app warnings accepted, dismissed and dismissed
wrongly; **errors the app brought in**; wrong lines confirmed when nothing was
flagged, or when marked "not checked". The last two look for trust the app hasn't
earned.

## Raters

Two clinicians score each handover from a transcript put into one plain format, so
that it doesn't show the method. They work alone, and a third settles differences.
Agreement is reported (weighted kappa). Raters guess the method at the end, to test
the blinding.

## Size

Not known, and not guessed. A pilot of 8 to 12 residents gives the spread of
discrepancies within a person, the time needed, and what goes wrong. The smallest
difference that matters is agreed by clinicians **before** the pilot is unblinded,
and the pilot's effect is not used as the expected effect. Pilot data are not
pooled with the main study.

## Analysis

Poisson or negative binomial mixed model of critical discrepancies per patient,
with method, period, sequence and case set as fixed effects and resident and
patient case as random. Everyone is analysed as randomised. The result is a rate
ratio with a 95% interval. Time is compared the same way on a log scale, against a
limit for "no slower" set in advance. Other outcomes are descriptive. The plan is
registered before the first main participant.

## Stopping and changes

A fault that makes the app show wrong information stops sessions until it is fixed;
data from before and after are kept apart. The app version is frozen for the main
study.

## Data

Audio is deleted once transcribed and checked. Transcripts are coded, with the key
held separately by the lead. The test phones hold made-up patients only.

## Ethics review

Submit: this protocol, consent form, case materials, data plan, and the app's known
faults. Points to raise: residents as a dependent group, stress from being tested,
what happens if someone's practice looks unsafe, conflict of interest of anyone who
built the app.

## What it can't show

Whether patients are safer. Simulation shows what residents do with made-up
patients while being watched.

## Later, and separately: an observational audit

If simulation is encouraging, a hospital could audit its **existing** handovers
against its records, with its own staff and approvals, and without this app touching
care. That gives the true starting rate of discrepancies. It needs its own protocol,
information governance approval, and ethics review or a formal waiver. A trial of
the app in care would come after that, and would need the safety case and device
classification settled first.
