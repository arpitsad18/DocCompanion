# Changelog

## Unreleased: HandoffGuard phase 2

Prototype, for made-up patients only.

**Handover checking**
- A typed line passes only if every telling word in it was checked. Otherwise it says
  which words weren't, and the next doctor sees "Not checked" too.
- New checks for the wrong sex, side, job time, job owner and direction of a result,
  and for planned items said to be stopped.
- Reads more ways of writing results and job states.
- Far fewer false "not on the job list" and "nothing shows this was done" alerts.
- One run on 450 sealed made-up handovers: silent critical mistakes 18 to 0 of 451,
  correct handovers with a false alert 67 to 7 of 150.
  [Results and limits](research/handoffguard/phase2/README.md).

**Scanning**
- Stops reading a page's longest lines twice. Same output on 24 pages, roughly 4–8%
  faster. Accuracy is unchanged.

**Development**
- `flutter analyze` is clean. It had failed on three notes in a research script.
- A test opens the handover from Ward, Today and Toolkit.
