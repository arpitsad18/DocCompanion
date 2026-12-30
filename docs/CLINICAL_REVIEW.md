# Clinical review record

**Status: no clinician has reviewed any calculator or cheat sheet in this app.**
All clinical content was drafted by AI. The app says so on every sheet and in
Settings › Safety. Don't remove those notices until the sign-off below is done.

This file says what was checked, how, and what wasn't, so a reviewer knows where
to start. Content is in `lib/features/tools/calculators.dart`,
`lib/features/tools/sheets.dart` and `lib/data/labs.dart`.

## Start here

These carry doses or thresholds that were **not** confirmed against a source.

| Where | Not confirmed |
|---|---|
| Sepsis | Hydrocortisone 200 mg a day (from the 2021 guideline). The 2026 guideline still suggests steroids in septic shock; its dose wasn't seen |
| Anaphylaxis | Children's IM adrenaline doses from 6 to 12 years and under 6 months |
| Asthma, obstetrics, poisoning, blood products, pressors, children's values | Every dose |
| Results screen | Reference ranges and critical limits (`lib/data/labs.dart`) |

## Calculators (64)

- **Formulas and points:** each was compared by hand with the published table or
  equation, and has an automated worked example in `test/calculators_test.dart`.
  The comparison was from knowledge of the publications. The original papers
  were not opened for each one.
- **Citations:** 58 were matched to their PubMed records. This confirms the
  reference is real and correctly cited, not that the formula was read from it.
- **Edges:** values are rounded the way they are shown before a cut-off is applied,
  so a creatinine rise of exactly 0.3 mg/dL counts as AKI stage 1.

## Cheat sheets (34)

| Level of checking | Sheets |
|---|---|
| Figures compared with the full text of the source | DKA and HHS (Diabetologia 2024;67:1455, doi 10.1007/s00125-024-06183-8) |
| Main points compared with published summaries only, not the full guideline | Sepsis (SSC 2026), high potassium (RCUK 2025), cardiac arrest and peri-arrest (AHA 2025, RCUK 2025), acute stroke (AHA/ASA 2026) |
| Reference matched to PubMed, text not compared | Status epilepticus, upper GI bleed, low potassium, low sodium, CSF and fluids (Light), I-PASS, SPIKES |
| Not checked against a source | All the others |

What was confirmed in the summaries:

- **SSC 2026:** MAP target 65, or 60 to 65 from age 65; noradrenaline first, vasopressin second.
- **RCUK 2025, hyperkalaemia:** calcium chloride 10%, 10 mL over 5 minutes; insulin 10 units with 25 g glucose; 10% glucose at 50 mL/h for 5 hours if glucose is under 7 mmol/L; salbutamol 10 to 20 mg; sodium zirconium cyclosilicate 10 g.
- **MHRA NatPSA/2023/007:** calcium gluconate 10% 30 mL, or calcium chloride 10% 10 mL, both 6.8 mmol. It says to give over 10 minutes; the sheet follows RCUK's 5 minutes for the chloride.
- **AHA 2025:** AF cardioversion from 200 J; adenosine 6 mg then 12 mg; atropine 1 mg.
- **RCUK 2025, slow rhythms:** atropine 500 μg, repeated to 3 mg; the four risk features for asystole.
- **AHA/ASA 2026:** alteplase or tenecteplase within 4.5 hours; blood pressure under 185/110 before and 180/105 for 24 hours after; systolic under 140 not recommended.
- **Tenecteplase in stroke:** 0.25 mg/kg, maximum 25 mg (European guideline and trial protocol; UK product information for the maximum).
- **Hyperosmolar state:** glucose 600 mg/dL (33.3 mmol/L) or more (Cleveland Clinic J Med 2025;92:152, reporting the 2024 consensus).
- **RCUK anaphylaxis:** adult 500 μg IM; 150 μg under 6 years.

## Region

Sheets mix UK and US practice and say which where doses differ. Law and consent
content is for England and Wales. A reviewer elsewhere should check drug names,
strengths, tube colours and legal content first.

## Regulation

Calculators that inform treatment may count as a medical device in some
countries (UK MDR, EU MDR, US FDA, India CDSCO). Nobody has assessed this. Get
advice before giving the app to anyone else.

## Sign-off

Add a row when a clinician has checked something against a current source.

| Item | Version or date | Reviewer and role | Source used | Date |
|---|---|---|---|---|
| | | | | |
