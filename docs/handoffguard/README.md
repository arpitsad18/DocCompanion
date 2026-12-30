# HandoffGuard

The ward list and handover part of DocCompanion. A prototype for testing with
made-up patients. **Not for use with real ones**: no clinician has reviewed it,
and nothing here has been tried on a ward.

- [What was tested, and how it did](../../research/handoffguard/README.md), and
  [phase 2, the latest checker](../../research/handoffguard/phase2/README.md)
- [What already exists](PRIOR_ART.md)
- [Draft protocol for a trial with residents](PHASE3_PROTOCOL.md)
- [How sharing between phones could work](SYNC_DESIGN.md)

## What it does

**Ward.** One card per inpatient: how sick, diagnosis, today's plan and when it
was last looked at, results with their time and direction, jobs with owner and
due time. A job is typed on one line: `bed 12 repeat K+ 6pm @Asha !`

**Handover.** One tap drafts an I-PASS handover from the chart and the day's
jobs. Every line can be edited, removed or added to. The draft is saved as it is
written, so a locked phone loses nothing. Each patient is confirmed on their own.

**Checking.** The handover is compared with the chart and differences are shown
beside the line, with what the chart says. A typed line passes only if every telling
word in it was read. If not, it names the ones that weren't (*Not checked:
“haemolysed”*), or says "Not checked against the chart". The next doctor sees "Not
checked" on that line too.

**Taking over.** The next doctor reads each patient on the same phone, may say it
back, and accepts. Open jobs move to them then, and not before.

**Scanning.** A photo of a printed lab report or history sheet is read on the
phone. Each value is shown next to its picture, and nothing is saved until
someone has gone through it.

## Rules it keeps

1. It says what the chart says. It never suggests care, and never changes the
   chart by itself.
2. "No word", "not done", "not recorded" and "out of date" are four different
   things and are shown as such.
3. A sheet with someone else's name or number can't be saved to a patient.
4. Handwriting is not read. It is shown as a picture to type from.
5. When it isn't sure, it holds back and says why.
6. No network, no plain-text files, no logs of patient details. The old
   plain-text and PDF handover exports were taken out.

## States of a job

| Shown as | Means |
|---|---|
| To do | Not due yet, or has no time |
| No word | Its time has passed and nobody has said anything |
| Sent | Sent, result not back |
| Not done | Somebody said it wasn't, with a reason if they gave one |
| Done | Somebody said it was |

An owner who hasn't tapped "Got it" shows as not acknowledged.

## Known limits

- One phone. The next doctor accepts on the giver's device. See the sync design.
- A scan that hasn't been saved waits behind the lock screen, but is lost if the
  phone closes the app. The photo stays and can be read again.
- Many typed lines are held as not checked: about 4 in 10 in wording the checker
  hadn't met. That means nobody compared them, not that they are wrong.
- Reference ranges and critical limits were drafted by AI and need review.
- iOS has never been built or run.
- Everything in the [test limits](../../research/handoffguard/README.md#limits).
