/// Built-in cheat sheets.
///
/// Drafted by AI from published guidelines and NOT reviewed by a clinician.
/// The app shows that on every sheet; docs/CLINICAL_REVIEW.md tracks what has
/// been checked against its source and what hasn't.
///
/// Bodies use the same light markup as the user's own sheets:
/// `# heading`, `- point`, `1. step`, `! warning`, `a | b | c` table row
/// (first row of a run is the header), anything else is a paragraph.
class Sheet {
  const Sheet(this.id, this.title, this.group, this.body, this.source, {this.keywords = '', this.tools = const []});
  final String id, title, group, body, source, keywords;

  /// Related calculators and sheets.
  final List<String> tools;
}

const sheetGroups = ['Emergencies', 'Common on call', 'Reading results', 'Bedside reference', 'Talking and handing over'];

const sheets = <Sheet>[
  // -------------------------------------------------------- emergencies
  Sheet('abcde', 'Sick patient: ABCDE', 'Emergencies', '''
# Before you touch them
- Get help early. Ask for a nurse, observations, monitoring, oxygen and the notes.
- Treat each problem as you find it, then go back to A.
# A  Airway
- Talking means open. Snoring, gurgling or stridor means it isn’t.
- Head tilt, chin lift, suction, airway adjunct. Call the anaesthetist early.
# B  Breathing
- Rate, saturation, effort, trachea, percussion, air entry.
- 15 L/min by reservoir mask if critically ill, then titrate: 94 to 98%, or 88 to 92% if at risk of CO₂ retention.
- Think tension pneumothorax, asthma, pulmonary oedema, PE, pneumonia.
# C  Circulation
- Pulse, blood pressure, capillary refill, urine output, ECG.
- Two large cannulas. Bloods with a gas and lactate, cultures if febrile.
- 250 to 500 mL crystalloid over under 15 minutes, then reassess. Smaller if there is heart failure.
# D  Disability
- ACVPU or GCS, pupils, glucose. Check the drug chart for sedatives and opioids.
# E  Exposure
- Temperature, rash, abdomen, calves, wounds, lines, drains.
# Then
1. Reassess from A after everything you do.
2. Decide: can they stay here, or do they need critical care?
3. Check the escalation plan and resuscitation status.
4. Tell your senior, using SBAR. Write it down with times.
''', 'Resuscitation Council UK, ABCDE approach; NICE CG174 for fluids', keywords: 'deteriorating assessment crash unwell', tools: ['calc:news2', 'sheet:sbar']),
  Sheet('als', 'Adult cardiac arrest', 'Emergencies', '''
# Start
1. Unresponsive and not breathing normally: call the arrest team, start compressions.
2. 100 to 120 a minute, 5 to 6 cm deep, full recoil. 30 compressions to 2 breaths.
3. Pads on, look at the rhythm. Change the compressor every 2 minutes.
# Shockable: VF or pulseless VT
1. Shock, then straight back to compressions for 2 minutes.
2. Energy: follow the device (biphasic, usually 120 to 200 J). If you don’t know, use the maximum.
3. Adrenaline 1 mg IV or IO after the 3rd shock (UK) or 2nd shock (AHA), then every 3 to 5 minutes.
4. Amiodarone 300 mg after the 3rd shock, 150 mg after the 5th. Lidocaine is the alternative.
# Not shockable: PEA or asystole
1. Adrenaline 1 mg IV or IO as soon as you have access, then every 3 to 5 minutes.
2. Compressions, rhythm check every 2 minutes.
# Airway
- Once a tracheal tube or supraglottic airway is in: continuous compressions with 10 breaths a minute. Use waveform capnography.
# Find the cause
4 Hs | 4 Ts
Hypoxia | Tension pneumothorax
Hypovolaemia | Tamponade
Hypo- or hyperkalaemia, metabolic | Thrombosis (coronary or pulmonary)
Hypothermia | Toxins
# Circulation back
- ABCDE, 12-lead ECG, saturation 94 to 98%, normal CO₂, MAP at least 65, glucose.
- Coronary angiography if ST elevation. Prevent fever for at least 36 to 72 hours if still comatose.
''', 'Resuscitation Council UK and AHA adult life support guidelines, 2025', keywords: 'cpr acls als vf vt pea asystole resus code', tools: ['sheet:peri', 'sheet:hyperk']),
  Sheet('peri', 'Fast and slow hearts with a pulse', 'Emergencies', '''
# First
- ABCDE, oxygen if low, monitor, 12-lead ECG, IV access. Correct potassium, magnesium and calcium.
- Life-threatening features: shock, syncope, myocardial ischaemia, severe heart failure.
# Slow, with a life-threatening feature
1. Atropine. AHA: 1 mg every 3 to 5 minutes. UK: 0.5 mg, repeated. Both stop at 3 mg.
2. Not enough: transcutaneous pacing, or adrenaline 2 to 10 μg/min, or dopamine 5 to 20 μg/kg/min.
3. Call for transvenous pacing.
- Also at risk of asystole: recent asystole, Mobitz II, complete block with broad QRS, pauses over 3 seconds.
# Fast, with a life-threatening feature
1. Synchronised shock, with sedation if conscious.
2. AF: start at 200 J or more. Narrow regular or monomorphic VT: 100 J. Follow the device guidance if it differs.
3. After 3 shocks: amiodarone 300 mg IV over 10 to 20 minutes, then shock again.
# Fast, stable
Rhythm | Do
Narrow, regular | Vagal manoeuvres. Adenosine 6 mg fast, then 12 mg. Then verapamil or a beta-blocker
Narrow, irregular | Probably AF: control the rate, think about anticoagulation
Broad, regular | VT until proven otherwise: amiodarone 300 mg over 10 to 60 minutes
Broad, irregular | Get help. AF with block, AF with pre-excitation, or torsades
! Torsades: magnesium 2 g IV over 10 minutes, stop QT-prolonging drugs.
! AF with pre-excitation: no adenosine, digoxin, verapamil or beta-blocker.
! Adenosine: avoid in asthma. Warn them it feels awful for a few seconds.
''', 'AHA 2025 and Resuscitation Council UK peri-arrest algorithms', keywords: 'bradycardia tachycardia svt af vt atropine adenosine cardioversion', tools: ['calc:qtc', 'calc:chads']),
  Sheet('ana', 'Anaphylaxis', 'Emergencies', '''
# Recognise
- Sudden onset and fast progression of airway, breathing or circulation problems. Skin changes help but can be absent.
# Act
1. Call for help. Remove the trigger. Lie them flat with legs raised (sit up if breathing is the problem).
2. Adrenaline IM, outer mid-thigh, now.
3. High-flow oxygen, monitor, IV access.
4. No better after 5 minutes: repeat the adrenaline, and give a fluid bolus.
5. No better after 2 doses: this is refractory. Get critical care help and start an adrenaline infusion.
# IM adrenaline, 1 mg/mL (1 in 1,000)
Age | Dose | Volume
Adult or over 12 | 500 μg | 0.5 mL
6 to 12 years | 300 μg | 0.3 mL
6 months to 6 years | 150 μg | 0.15 mL
Under 6 months | 100 to 150 μg | 0.1 to 0.15 mL
# Fluids
- Adult 500 to 1,000 mL, child 10 mL/kg, crystalloid, fast. Repeat as needed.
! Antihistamines and steroids are not first-line and must not delay adrenaline.
! Don’t let them stand or walk: sudden death can follow a change of posture.
# Afterwards
- Mast cell tryptase as soon as possible, again at 1 to 2 hours, and no later than 4 hours.
- Observe 2, 6 or 12 hours by severity. Two auto-injectors, training, allergy referral.
''', 'Resuscitation Council UK, Emergency treatment of anaphylaxis, 2021 (doses in line with ERC). US practice: 0.3 to 0.5 mg IM in adults', keywords: 'allergy epinephrine allergic shock'),
  Sheet('sepsis', 'Sepsis: first hours', 'Emergencies', '''
# Suspect it
- Possible infection plus a rising early warning score, new confusion, low blood pressure or high lactate.
- Use NEWS2 or similar to screen. qSOFA alone misses too many.
# Straight away
1. Senior review. Oxygen to 94 to 98% (88 to 92% if at risk of CO₂ retention).
2. Lactate, blood cultures and other cultures before antibiotics if that causes no real delay.
3. IV antibiotics by local policy:
- Shock, or sepsis definite or probable: immediately, within 1 hour.
- Sepsis only possible and no shock: investigate fast, and give within 3 hours if still concerned.
4. Low blood pressure or lactate of 4 or more: crystalloid, about 30 mL/kg in the first 3 hours, reassessing after each bolus.
5. Find and control the source: drain it, remove it, operate.
# Still low blood pressure
- Noradrenaline first. It can start through a good peripheral cannula while you wait for a central line.
- Target MAP 65. In people 65 and over, 60 to 65 is reasonable.
- Add vasopressin if the noradrenaline dose keeps climbing.
- Consider hydrocortisone 200 mg a day if vasopressors are still needed.
# Keep going
- Repeat lactate if it was raised. Urine output, glucose, daily antibiotic review.
''', 'Surviving Sepsis Campaign 2026 (read in summary, not full text); hydrocortisone dose from the 2021 guideline', keywords: 'septic shock antibiotics lactate', tools: ['calc:news2', 'calc:sofa', 'calc:map']),
  Sheet('dka', 'DKA and HHS', 'Emergencies', '''
# DKA: all three
- Glucose 200 mg/dL (11.1 mmol/L) or more, or known diabetes
- Ketones: blood beta-hydroxybutyrate 3.0 mmol/L or more, or urine 2+ or more
- pH under 7.3, or bicarbonate under 18 mmol/L, or both
! On an SGLT2 inhibitor the glucose can be near normal. Check ketones anyway.
# How bad
Grade | pH | Bicarbonate
Mild | 7.25 to 7.30 | 15 to 18
Moderate | 7.0 to 7.25 | 10 to under 15
Severe | under 7.0 | under 10
# Treat
1. Fluid: 0.9% saline or balanced crystalloid, 500 to 1,000 mL/h for the first 2 to 4 hours. In heart failure, dialysis or older people, 250 mL boluses with review.
2. Potassium before insulin:
- Under 3.5: hold insulin, replace at 10 mmol/h until over 3.5.
- 3.5 to 5.0: add 20 to 30 mmol to each litre, aiming for 4 to 5.
- Over 5.0: none yet, recheck.
3. Insulin: 0.1 units/kg/h IV, fixed rate. Continue their usual basal insulin.
4. Glucose under 250 mg/dL (13.9 mmol/L): add 5 to 10% dextrose and halve insulin to 0.05 units/kg/h.
5. Bicarbonate only if pH is under 7.0.
6. Look for the cause: infection, missed insulin, MI, drugs.
# Monitor
- Glucose every 1 to 2 hours. Electrolytes, ketones and venous pH every 4 hours, sooner early on.
# Resolved when
- Ketones under 0.6 mmol/L, and pH 7.3 or more or bicarbonate 18 or more, and glucose ideally under 200 mg/dL (11.1 mmol/L).
- Give subcutaneous basal insulin 1 to 2 hours before stopping the infusion.
# HHS
- Very high glucose (600 mg/dL, 33.3 mmol/L, or more) and high osmolality, without marked ketosis or acidosis.
- Fluid first. Sodium should fall no faster than 10 mmol/L in 24 hours, glucose by no more than 90 to 120 mg/dL (5 to 6.7 mmol/L) an hour.
''', 'ADA, EASD, JBDS, AACE and DTS consensus report, Diabetologia 2024;67:1455 (doi 10.1007/s00125-024-06183-8)', keywords: 'diabetic ketoacidosis hyperglycaemia insulin hhs ketones', tools: ['calc:osm', 'calc:nacorr', 'calc:ag']),
  Sheet('hyperk', 'High potassium', 'Emergencies', '''
# Grade it
Level | mmol/L
Mild | 5.5 to 5.9
Moderate | 6.0 to 6.4
Severe | 6.5 or more
- 12-lead ECG now: tall tented T waves, flat P waves, broad QRS, sine wave, bradycardia.
- Haemolysed sample? Repeat on a gas machine, but don’t wait if the ECG is abnormal.
# Protect the heart: severe, or any ECG change
1. Calcium chloride 10%, 10 mL IV over 5 minutes, or calcium gluconate 10%, 30 mL IV over 10 minutes.
2. Repeat the ECG. Repeat the dose if changes remain after 5 to 10 minutes.
! 10 mL of gluconate is a third of the dose. The two calcium salts aren’t interchangeable by volume.
# Shift it into cells: moderate and severe
1. 10 units soluble insulin with 25 g glucose IV over 15 minutes.
2. If glucose was under 7 mmol/L (126 mg/dL) beforehand, follow with 10% glucose at 50 mL/h for 5 hours.
3. Salbutamol 10 to 20 mg nebulised as well. Use 10 mg in heart disease.
! Check glucose at 15, 30 and 60 minutes, then hourly up to 6 hours. Late hypoglycaemia is common.
# Remove it
- Sodium zirconium cyclosilicate 10 g by mouth.
- Stop potassium, ACE inhibitors, ARBs, spironolactone, trimethoprim, NSAIDs.
- Refractory, or anuric: dialysis. Call nephrology early.
''', 'Resuscitation Council UK special circumstances 2025; MHRA alert NatPSA/2023/007 on calcium doses', keywords: 'hyperkalaemia hyperkalemia calcium gluconate insulin dextrose', tools: ['calc:aki']),
  Sheet('asthma', 'Acute severe asthma', 'Emergencies', '''
# How bad
Severe (any one) | Life-threatening (any one)
Peak flow 33 to 50% | Peak flow under 33%
Rate 25 or more | SpO₂ under 92%, PaO₂ under 8 kPa (60 mmHg)
Heart rate 110 or more | Normal PaCO₂, silent chest, cyanosis
Can’t finish a sentence | Exhaustion, confusion, low blood pressure, arrhythmia
! A raised PaCO₂ is near-fatal. Call critical care now.
# Treat
1. Oxygen to 94 to 98%.
2. Salbutamol 5 mg by oxygen-driven nebuliser, back to back if needed.
3. Ipratropium 500 μg nebulised every 4 to 6 hours.
4. Prednisolone 40 to 50 mg by mouth, or hydrocortisone 100 mg IV.
5. Not responding: magnesium sulfate 1.2 to 2 g IV over 20 minutes.
6. Senior and critical care review. Aminophylline or IV salbutamol only with them.
# Check
- Gas if SpO₂ is under 92% or life-threatening. Chest X-ray if you suspect pneumothorax, consolidation, or they aren’t improving. Potassium falls with salbutamol.
# Going home
- Peak flow over 75%, stable on their usual inhalers for 12 to 24 hours, inhaler technique checked, written plan, prednisolone for at least 5 days, review within 2 working days.
''', 'BTS/SIGN 158 acute asthma; GINA', keywords: 'wheeze salbutamol nebuliser bronchospasm'),
  Sheet('seizure', 'Status epilepticus', 'Emergencies', '''
# 0 to 5 minutes
- Time it. ABCDE, oxygen, recovery position. Glucose now.
- Glucose low: treat it. Alcohol or malnutrition: IV thiamine first.
- Pregnant or just delivered: this is eclampsia. Magnesium 4 g IV.
# 5 minutes: benzodiazepine
- IV access: lorazepam 4 mg IV (0.1 mg/kg in children, max 4 mg).
- No IV: midazolam 10 mg IM or buccal, or diazepam 10 mg rectally.
- Still fitting after 5 to 10 minutes: one more dose. Count what was given before arrival.
# 10 to 20 minutes: second line, one of
Drug | IV dose | Watch for
Levetiracetam | 60 mg/kg, max 4,500 mg, over 10 min | Few problems
Valproate | 40 mg/kg, max 3,000 mg, over 10 min | Not in pregnancy, liver or mitochondrial disease
Fosphenytoin | 20 mg PE/kg, max 1,500 mg, over 10 min | ECG and blood pressure monitoring
# Past 30 minutes: refractory
- Anaesthetist. Intubate, general anaesthesia (propofol, midazolam or thiopental), EEG.
# Meanwhile
- Bloods: glucose, sodium, calcium, magnesium, drug levels, toxicology, gas. CT head if first fit, focal signs, fever or head injury. Think infection and encephalitis.
''', 'ESETT, N Engl J Med 2019;381:2103; NICE NG217; AES 2016', keywords: 'fit convulsion epilepsy lorazepam levetiracetam'),
  Sheet('stroke', 'Acute stroke', 'Emergencies', '''
# First 10 minutes
1. When were they last known well? Write down the clock time.
2. ABCDE and glucose. Hypoglycaemia mimics stroke.
3. NIHSS, blood pressure, weight, anticoagulants.
4. Stroke call. CT and CT angiogram straight away.
# Ischaemic
- Thrombolysis within 4.5 hours: tenecteplase 0.25 mg/kg (max 25 mg) single bolus, or alteplase 0.9 mg/kg (max 90 mg), 10% as a bolus and the rest over 60 minutes.
- Thrombectomy for large vessel occlusion: within 6 hours, and up to 24 hours if imaging selects them.
- Aspirin 300 mg once bleeding is excluded. After thrombolysis, wait 24 hours and re-scan first.
# Blood pressure
When | Target
Before thrombolysis | under 185/110
24 hours after thrombolysis or thrombectomy | under 180/105
No reperfusion treatment | treat only above 220/120
! After successful thrombectomy, don’t drive systolic below 140: it does harm.
# Haemorrhage
- Reverse anticoagulation now. Systolic towards 130 to 140 within an hour or so. Neurosurgical opinion.
# Everyone
- Nil by mouth until a swallow screen. Glucose 7.8 to 10 mmol/L (140 to 180 mg/dL). Treat fever. Stroke unit.
- Minor stroke or high-risk TIA: aspirin plus clopidogrel for 21 days, then one of them.
''', 'AHA/ASA 2026 ischaemic stroke guideline (read in summary, not full text), Stroke, doi 10.1161/STR.0000000000000513; AHA/ASA 2022 haemorrhage guideline', keywords: 'cva thrombolysis tenecteplase alteplase tia fast', tools: ['calc:nihss', 'calc:abcd2']),
  Sheet('acs', 'Chest pain and ACS', 'Emergencies', '''
# First 10 minutes
1. 12-lead ECG within 10 minutes, and repeat it if pain continues.
2. Aspirin 300 mg chewed.
3. Glyceryl trinitrate if systolic is over 90. Not with right ventricular infarction or a recent PDE5 inhibitor.
4. Morphine in small IV doses if needed. Oxygen only if saturation is low (under 90 to 92%).
# ST elevation counts when
- 1 mm or more in two neighbouring leads, except V2 and V3:
- Men 40 and over 2 mm, men under 40 2.5 mm, women 1.5 mm
- With symptoms, treat as STEMI too: posterior infarction (ST depression V1 to V3, check V7 to V9), Sgarbossa-positive left bundle block.
# STEMI
- Primary PCI if it can be done within 120 minutes. Otherwise thrombolysis within 10 minutes of deciding, then transfer.
# No ST elevation
- High-sensitivity troponin at 0 and 1 or 2 hours (or 3 hours by local assay).
- Rising: antiplatelet, anticoagulant, angiography timed by risk. Immediately if unstable or still in pain.
# Which wall
Leads | Wall | Artery
V1 to V4 | Anteroseptal | LAD
I, aVL, V5, V6 | Lateral | Circumflex
II, III, aVF | Inferior | Right coronary, sometimes circumflex
! Inferior infarct: do right-sided leads (V4R) before nitrates.
# Don’t miss
- Aortic dissection, PE, tension pneumothorax, pericarditis, oesophageal rupture.
''', 'ESC 2023 ACS guideline; Fourth Universal Definition of MI, 2018', keywords: 'myocardial infarction stemi nstemi troponin mi', tools: ['calc:heart', 'calc:timi', 'sheet:ecg']),
  Sheet('obs', 'Obstetric emergencies', 'Emergencies', '''
# Bleeding after birth
1. Call for help: obstetrician, anaesthetist, midwife, blood bank.
2. Oxygen, two large cannulas, crossmatch, warm fluids. Weigh the blood loss.
3. Rub up the uterus. Empty the bladder. Bimanual compression.
4. Four Ts: tone, trauma, tissue, thrombin.
Drug | Dose | Avoid in
Oxytocin | 5 units slow IV, then 40 units over 4 hours | 
Ergometrine | 500 μg IM or slow IV | High blood pressure
Carboprost | 250 μg IM every 15 min, max 8 | Asthma
Misoprostol | 800 μg under the tongue | 
Tranexamic acid | 1 g IV, within 3 hours of birth | 
5. Still bleeding: theatre. Balloon, sutures, embolisation, hysterectomy.
# Eclampsia
1. ABCDE, left lateral, oxygen.
2. Magnesium sulfate 4 g IV over 5 to 15 minutes, then 1 g/h for 24 hours after the last fit or birth.
3. Another fit: 2 g more over 5 minutes.
4. Systolic 160 or over: labetalol, hydralazine or oral nifedipine.
5. Deliver once stable.
! Magnesium toxicity: lost reflexes, slow breathing. Stop it. Give calcium gluconate 10%, 10 mL IV.
''', 'RCOG Green-top 52; WHO 2017 and 2025 PPH guidance; NICE NG133', keywords: 'pph postpartum haemorrhage pre-eclampsia eclampsia magnesium'),
  Sheet('antidote', 'Poisoning and antidotes', 'Emergencies', '''
! Call your poisons service (UK NPIS, TOXBASE. US 1-800-222-1222. India AIIMS NPIC 1800 116 117).
# First
- ABCDE, glucose, ECG (QRS and QT), gas, paracetamol and salicylate levels at 4 hours, temperature.
- Activated charcoal 50 g if within an hour and the airway is safe.
# Antidotes
Poison | Antidote
Paracetamol | Acetylcysteine IV by local regimen
Opioids | Naloxone 100 to 400 μg IV, titrated to breathing. Infusion if long-acting
Beta-blocker | Glucagon 5 to 10 mg IV, high-dose insulin
Calcium channel blocker | Calcium, high-dose insulin with glucose
Tricyclics (QRS over 100 to 120 ms) | Sodium bicarbonate 8.4%, 50 to 100 mL
Digoxin | Digoxin-specific antibody fragments
Organophosphate | Atropine 2 to 3 mg IV, double every 5 min until chest is dry. Pralidoxime
Methanol, ethylene glycol | Fomepizole or ethanol, dialysis
Carbon monoxide | 100% oxygen
Cyanide | Hydroxocobalamin 5 g IV
Local anaesthetic | Lipid emulsion 20%, 1.5 mL/kg
Methaemoglobinaemia | Methylthioninium chloride 1 to 2 mg/kg (not in G6PD deficiency)
Iron | Desferrioxamine
Warfarin | Vitamin K, prothrombin complex if bleeding
Dabigatran | Idarucizumab 5 g
Apixaban, rivaroxaban | Prothrombin complex, or andexanet alfa where available
Heparin | Protamine
Benzodiazepine | Support breathing. Flumazenil rarely: it can cause fits
''', 'TOXBASE and Goldfrank’s Toxicologic Emergencies, general principles', keywords: 'overdose toxicology naloxone nac poison'),

  // ----------------------------------------------------------- on call
  Sheet('hypok', 'Low potassium', 'Common on call', '''
Grade | mmol/L
Mild | 3.0 to 3.4
Moderate | 2.5 to 2.9
Severe | under 2.5, or symptoms or ECG change
- ECG: flat T, U waves, ST depression, long QU, ectopics.
# Treat
- Mild: oral, 40 to 80 mmol a day in divided doses.
- Severe or can’t take oral: IV, on a monitor.
! Peripheral line: no more than 40 mmol in a litre and 10 mmol an hour. Up to 20 mmol an hour only with central access and cardiac monitoring. Never as a bolus.
- Check magnesium and replace it, or the potassium won’t stay up.
# Why
- Vomiting, diarrhoea, diuretics, insulin, salbutamol, refeeding, hyperaldosteronism.
''', 'NHS and hospital consensus; Gennari FJ, N Engl J Med 1998;339:451', keywords: 'hypokalaemia hypokalemia kcl'),
  Sheet('hypona', 'Low sodium', 'Common on call', '''
# Severe symptoms (fits, coma, vomiting, drowsy)
1. Hypertonic 3% saline: 150 mL over 20 minutes (Europe) or 100 mL over 10 minutes (US). Can repeat twice.
2. Aim for a rise of 5 mmol/L, then stop. That is usually enough to stop fits.
3. High dependency. Sodium every 2 to 4 hours.
! Limit: 10 mmol/L in the first 24 hours and 8 in each 24 after. Keep to 8 or less with alcohol, malnutrition, liver disease, low potassium or sodium of 105 or less.
# Otherwise find out why
1. Serum osmolality under 275? If not: glucose, lipids, protein, mannitol.
2. Urine osmolality 100 or under: drinking too much, or too little solute.
3. Urine sodium 30 or under: dry (gut or skin loss), heart failure, cirrhosis, nephrotic.
4. Urine sodium over 30: SIADH, diuretics, adrenal insufficiency, hypothyroid, kidney disease.
- Look at the drug chart: thiazides, SSRIs, carbamazepine, PPIs.
# Treat
- Dry: 0.9% saline. Overloaded: restrict fluid, treat the cause. SIADH: restrict fluid.
! Correcting too fast: stop, give 5% dextrose or desmopressin with senior advice.
''', 'European clinical practice guideline, Spasovski G, Eur J Endocrinol 2014;170:G1; Verbalis JG, Am J Med 2013', keywords: 'hyponatraemia hyponatremia siadh hypertonic', tools: ['calc:nachange', 'calc:osm']),
  Sheet('hypo', 'Low blood sugar', 'Common on call', '''
- Under 4 mmol/L (70 mg/dL) in someone with diabetes on treatment.
# Awake and can swallow
1. 15 to 20 g of fast sugar: 150 to 200 mL fruit juice, or 4 to 5 glucose tablets.
2. Recheck at 10 to 15 minutes. Repeat up to 3 times.
3. Then a slower carbohydrate: toast, two biscuits, the next meal.
# Drowsy, fitting or nil by mouth
1. ABCDE. Stop any insulin infusion.
2. IV glucose over 10 to 15 minutes: 20%, 75 to 100 mL, or 10%, 150 to 200 mL.
3. No IV access: glucagon 1 mg IM. Works poorly in liver disease, starvation or after alcohol.
4. Recheck in 10 minutes.
# After
- Find the cause. Don’t omit the next basal insulin dose: review it.
! Sulfonylurea or long-acting insulin: it will come back. Admit, watch for 24 hours or more.
''', 'JBDS-IP hospital hypoglycaemia guideline', keywords: 'hypoglycaemia hypoglycemia glucose dextrose glucagon'),
  Sheet('gib', 'Upper GI bleed', 'Common on call', '''
1. ABCDE. Two large cannulas, crossmatch, clotting, gas with lactate.
2. Transfuse at haemoglobin under 70 g/L (7 g/dL), aiming for 70 to 90. Aim higher with heart disease.
3. Platelets if bleeding and under 50. Prothrombin complex if on warfarin and bleeding.
4. Glasgow–Blatchford score. 0 to 1 can usually go home.
5. Endoscopy straight after resuscitation if unstable, otherwise within 24 hours.
# Think varices if cirrhosis
- Terlipressin 2 mg IV every 6 hours. Caution in ischaemic heart disease.
- Antibiotic: ceftriaxone 1 g IV or local choice. It saves lives.
- Early gastroenterology. Balloon tamponade or TIPS if uncontrolled.
# Drugs
- Stop NSAIDs. Aspirin for secondary prevention: restart as soon as bleeding is controlled.
- High-dose PPI after endoscopy if high-risk ulcer.
! Tranexamic acid doesn’t help and causes clots (HALT-IT).
''', 'NICE CG141; ESGE 2021; HALT-IT, Lancet 2020;395:1927', keywords: 'haematemesis melaena varices terlipressin', tools: ['calc:gbs']),
  Sheet('copd', 'COPD flare-up', 'Common on call', '''
1. Oxygen to 88 to 92%, by Venturi mask. Gas within 30 to 60 minutes.
2. Salbutamol 2.5 to 5 mg and ipratropium 500 μg nebulised, driven by air if CO₂ is high.
3. Prednisolone 30 mg (UK) or 40 mg (GOLD) for 5 days.
4. Antibiotic if sputum is purulent, or there is consolidation.
5. Chest X-ray, ECG, bloods, theophylline level if they take it.
# Non-invasive ventilation
- pH under 7.35 with PaCO₂ over 6.5 kPa (49 mmHg) and rate over 23, after an hour of full medical treatment.
- Decide and document first: is intubation an option if it fails?
- Recheck the gas at 1 hour, then 4 to 6 hours.
! pH under 7.25, exhaustion or drowsiness: critical care now.
''', 'NICE NG115; GOLD; BTS/ICS 2016 ventilatory management', keywords: 'copd niv exacerbation', tools: ['calc:abg']),
  Sheet('transfuse', 'Transfusion reactions', 'Common on call', '''
! Any reaction: stop, keep the line open with saline, check the patient’s identity against the bag, ABCDE.
What you see | Think | Do
Rise of 1 to 2 °C, otherwise well | Febrile, non-haemolytic | Paracetamol. Restart slowly
Itch, hives only | Mild allergy | Antihistamine. Restart slowly
Fever, loin pain, dark urine, low BP | ABO mismatch | Stop for good. Fluids, send bag and samples, haematologist, critical care
Rigors, high fever, collapse early on | Bacterial contamination | Stop. Cultures of patient and bag, broad antibiotics
Wheeze, swelling, low BP | Anaphylaxis | Adrenaline IM
Breathless, high BP, raised JVP | TACO (overload) | Sit up, oxygen, diuretic
Breathless, low or normal BP, within 6 h | TRALI | Oxygen, ventilate. Not diuretics
# Send
- Repeat group and crossmatch, FBC, clotting, bilirubin, haptoglobin, LDH, direct antiglobulin test, urine for haemoglobin. Report it.
''', 'BSH guideline on acute transfusion reactions; SHOT', keywords: 'blood taco trali haemolysis'),
  Sheet('death', 'Confirming a death', 'Common on call', '''
# Before you go in
- Resuscitation status, identity, who is with them. Introduce yourself and say why you’re there.
# Confirm, watching for at least 5 minutes
1. Check identity from the wristband.
2. No response to voice or to pressure above the eye.
3. No central pulse and no heart sounds.
4. No breath sounds or effort.
5. Pupils fixed, no corneal reflex.
- Any sign of life restarts the 5 minutes.
# Write
- Date and time of confirmation, findings, who was present, any pacemaker or implant, your name, grade and registration number.
# Then
- Tell the family, the nurse in charge and the consultant.
- Does the coroner or medical examiner need to know? Sudden, unexplained, injury, surgery, custody, poisoning, work-related.
''', 'Academy of Medical Royal Colleges, Code of Practice for the Diagnosis and Confirmation of Death', keywords: 'verification certify died'),

  // ---------------------------------------------------- reading results
  Sheet('abg', 'Reading a blood gas', 'Reading results', '''
1. Is the patient sick? Look at oxygen first, and what they were breathing.
2. pH: under 7.35 acid, over 7.45 alkaline.
3. PaCO₂: does it explain the pH? High goes with acid, low with alkaline.
4. Bicarbonate: does it explain the pH? Low goes with acid, high with alkaline.
5. Is the other system compensating as much as it should?
6. Anion gap, even if the pH is normal.
# Expected compensation
Problem | Expect
Metabolic acidosis | PaCO₂ = 1.5 × HCO₃ + 8 (± 2) mmHg
Metabolic alkalosis | PaCO₂ rises 0.7 per 1 rise in HCO₃
Respiratory acidosis | HCO₃ up 1 (acute) or 4 (chronic) per 10 mmHg
Respiratory alkalosis | HCO₃ down 2 (acute) or 4 to 5 (chronic) per 10 mmHg
# Normal
Value | mmHg | kPa
PaO₂ on air | 80 to 100 | 10.6 to 13.3
PaCO₂ | 35 to 45 | 4.7 to 6.0
# Causes
- Raised gap acidosis: lactate, ketones, kidney failure, toxins (salicylate, methanol, glycols).
- Normal gap acidosis: diarrhoea, saline, renal tubular acidosis, acetazolamide.
- Metabolic alkalosis: vomiting, diuretics, high aldosterone.
- Venous gas: pH about 0.03 lower, PCO₂ about 5 mmHg higher. Don’t use it for oxygen.
''', 'Berend K, N Engl J Med 2014;371:1434', keywords: 'arterial blood gas acidosis alkalosis vbg', tools: ['calc:abg', 'calc:ag', 'calc:aa']),
  Sheet('ecg', 'Reading an ECG', 'Reading results', '''
# Before reading
- Name, date, time, symptoms at the time. 25 mm/s and 10 mm/mV? Compare with an old one.
# In order
1. Rate: 300 ÷ large squares, or QRS complexes in 10 seconds × 6.
2. Rhythm: regular? P before every QRS?
3. Axis: I and II both up is normal. I up and II down is left. I down is right.
4. P wave, PR, QRS, ST, T, QT.
Interval | Normal | Small squares
PR | 120 to 200 ms | 3 to 5
QRS | under 120 ms | under 3
QTc, men | under 450 ms | 
QTc, women | under 460 ms | 
# Patterns
- Hyperkalaemia: tall T, flat P, broad QRS.
- PE: sinus tachycardia, right heart strain (T inversion V1 to V4), S1Q3T3.
- Pericarditis: widespread saddle ST elevation, PR depression.
- Left bundle: broad QRS, deep S in V1, broad notched R in V6. Right bundle: RSR′ in V1, wide S in V6.
- LVH: S in V1 plus R in V5 or V6 over 35 mm.
# Don’t miss
- Wellens: deep or biphasic T in V2 and V3, pain-free. Critical LAD.
- De Winter: ST depression rising into tall T in V1 to V6. Treat as STEMI.
- Brugada, long QT, pre-excitation (short PR, delta wave), hypertrophic cardiomyopathy in anyone who fainted.
''', 'AHA/ACCF/HRS standardisation statements, 2009', keywords: 'electrocardiogram axis wellens intervals', tools: ['calc:qtc', 'sheet:acs']),
  Sheet('cxr', 'Reading a chest X-ray', 'Reading results', '''
# Quality: RIPE
- Rotation: clavicles equal distance from the spine.
- Inspiration: 5 to 6 anterior ribs visible.
- Projection: AP makes the heart look bigger.
- Exposure: vertebrae just visible behind the heart.
# ABCDE
1. Airway: trachea central? Carina, hila (left is higher).
2. Breathing: compare zones side to side. Trace the pleura for a lung edge.
3. Cardiac: under half the chest width on PA. Borders sharp?
4. Diaphragm: right higher. Free air under it? Costophrenic angles sharp?
5. Everything else: bones, soft tissue, lines and tubes.
# Look again at
- Apices, behind the heart, hila, below the diaphragm.
# Tubes
Device | Should sit
Tracheal tube | 3 to 5 cm above the carina
Nasogastric tube | Down the midline, past the carina, below the left diaphragm
Central line | Tip at the SVC and right atrium junction
Chest drain | In the pleural space, all holes inside the chest
# Lost borders
- Right heart border: right middle lobe. Left heart border: lingula. Diaphragm: lower lobe.
''', 'Standard radiology teaching; NPSA nasogastric tube guidance', keywords: 'cxr radiograph xray pneumothorax ng tube'),
  Sheet('cthead', 'Reading a CT head', 'Reading results', '''
# Blood Can Be Very Bad
1. Blood: bright when fresh, grey at 1 to 2 weeks, dark later.
2. Cisterns: open and symmetrical? Blood in them?
3. Brain: midline shift, loss of grey–white difference, sulci, dark areas.
4. Ventricles: big, squashed, blood in them?
5. Bone: fractures, on bone windows. Look at sinuses and mastoids.
# Which bleed
Type | Looks like
Extradural | Lens-shaped, stops at sutures
Subdural | Crescent, crosses sutures, not the midline
Subarachnoid | In sulci and cisterns
Intracerebral | In the brain itself
# Early stroke
- Dense artery, lost insular ribbon, blurred basal ganglia, flat sulci. An early CT can be normal.
# Hounsfield units
Tissue | About
Air | −1000
Fat | −100 to −50
Water, CSF | 0 to 15
White matter | 20 to 30
Grey matter | 35 to 45
Fresh blood | 50 to 80
Bone | 400 and over
''', 'Standard radiology teaching (Perron mnemonic)', keywords: 'ct brain haemorrhage hounsfield', tools: ['calc:cthead']),
  Sheet('csf', 'CSF, pleural and ascitic fluid', 'Reading results', '''
# CSF
 | Cells | Protein | Glucose
Normal | under 5 white cells | 0.15 to 0.45 g/L | over 60% of blood
Bacterial | 100s to 1000s, neutrophils | High | Under 40% of blood
Viral | 5 to 1000, lymphocytes | Slightly high | Normal
TB | 5 to 500, lymphocytes | Very high | Very low
Fungal | 5 to 500, lymphocytes | High | Low
- Normal opening pressure: 6 to 25 cmH₂O.
- Take blood glucose at the same time. Bloody tap: allow about 1 white cell for 500 to 1000 red cells.
- Xanthochromia for subarachnoid bleed: 12 hours or more after onset.
# Pleural fluid: exudate if any one (Light)
- Fluid to serum protein over 0.5
- Fluid to serum LDH over 0.6
- Fluid LDH over two thirds of the upper limit for serum
! pH under 7.2, pus, or organisms: drain it.
# Ascites
- Serum minus ascitic albumin 11 g/L (1.1 g/dL) or more: portal hypertension.
- Neutrophils 250/mm³ or more: spontaneous bacterial peritonitis. Treat now, with albumin.
''', 'Light RW, Ann Intern Med 1972;77:507; BTS pleural 2023; EASL 2018', keywords: 'lumbar puncture meningitis light criteria saag sbp effusion'),

  // --------------------------------------------------- bedside reference
  Sheet('tubes', 'Blood tubes and order of draw', 'Bedside reference', '''
@tubes
# Tips
- Fill the blue tube to the line, or clotting results are wrong.
- EDTA (purple) contaminating a chemistry tube gives a false high potassium and low calcium.
- Turn gently. Shaking bursts cells and raises potassium.
- With a winged set, use a discard tube before a blue tube to fill the dead space.
- Label at the bedside, from the wristband.
''', 'CLSI GP41 order of draw. Colours follow the ISO/US scheme: check your own lab’s chart', keywords: 'phlebotomy vacutainer edta citrate'),
  Sheet('fluids', 'IV fluids', 'Bedside reference', '''
# What’s in a litre (mmol)
Fluid | Na | Cl | K | Other
0.9% saline | 154 | 154 | 0 | 
Hartmann’s | 131 | 111 | 5 | Ca 2, lactate 29
Ringer’s lactate (US) | 130 | 109 | 4 | Ca 1.4, lactate 28
Plasma-Lyte 148 | 140 | 98 | 5 | Mg 1.5, acetate, gluconate
0.45% saline | 77 | 77 | 0 | 
5% dextrose | 0 | 0 | 0 | Glucose 50 g
0.18% saline, 4% dextrose | 31 | 31 | 0 | Glucose 40 g
3% saline | 513 | 513 | 0 | 
# The five Rs
1. Resuscitation: 500 mL crystalloid in under 15 minutes, then reassess. Over 2 L: get help.
2. Routine maintenance, a day: water 25 to 30 mL/kg, sodium, potassium and chloride 1 mmol/kg each, glucose 50 to 100 g.
3. Replacement: match what is being lost.
4. Redistribution: think about oedema, sepsis, third spacing.
5. Reassessment: weight, fluid balance and electrolytes every day.
- Older, frail, heart or kidney failure: 20 to 25 mL/kg a day.
''', 'NICE CG174; product data', keywords: 'saline hartmanns ringers dextrose maintenance', tools: ['calc:maint']),
  Sheet('oxygen', 'Oxygen devices', 'Bedside reference', '''
Device | Flow, L/min | Oxygen, about
Nasal cannula | 1 to 4 | 24 to 36%
Simple mask | 5 to 10 | 40 to 60%
Venturi, blue | 2 | 24%
Venturi, white | 4 | 28%
Venturi, yellow | 8 | 35%
Venturi, red | 10 | 40%
Venturi, green | 15 | 60%
Reservoir mask | 15 | 60 to 90%
High-flow nasal | up to 60 | 21 to 100%
- Target 94 to 98%. At risk of CO₂ retention: 88 to 92%.
! Never run a simple mask under 5 L/min: they rebreathe CO₂.
- Venturi colours vary by maker. Read the flow printed on the valve.
''', 'BTS guideline for oxygen use in adults, 2017', keywords: 'venturi mask nasal hypoxia'),
  Sheet('pressors', 'Vasopressors and inotropes', 'Bedside reference', '''
Drug | Usual range | Mainly
Noradrenaline | 0.05 to 0.5 μg/kg/min | Vasoconstriction. First choice in septic shock
Adrenaline | 0.05 to 0.5 μg/kg/min | Both. Raises lactate and glucose
Vasopressin | 0.03 units/min, fixed | Vasoconstriction. Added to noradrenaline
Dobutamine | 2.5 to 20 μg/kg/min | Contractility. Can drop blood pressure
Dopamine | 2 to 20 μg/kg/min | Both. More arrhythmias
Phenylephrine | 50 to 100 μg boluses | Vasoconstriction
Metaraminol | 0.5 to 1 mg boluses | Vasoconstriction
- Extravasation: stop, aspirate, phentolamine around the site.
! Concentrations differ between hospitals. Use your unit’s chart and a second checker.
''', 'Usual critical care ranges', keywords: 'noradrenaline norepinephrine inotrope icu', tools: ['calc:infusion', 'calc:map']),
  Sheet('paedsv', 'Children: normal observations', 'Bedside reference', '''
Age | Breaths | Heart rate | Systolic, median (low limit)
1 month | 25 to 60 | 110 to 180 | 75 (50)
1 year | 20 to 50 | 100 to 170 | 95 (70)
2 years | 18 to 40 | 90 to 160 | 98 (73)
5 years | 17 to 30 | 70 to 140 | 100 (75)
10 years | 14 to 25 | 60 to 120 | 110 (80)
# Weight, if you can’t weigh them
- 1 to 5 years: 2 × age + 8 kg
- 6 to 12 years: 3 × age + 7 kg
# Worrying signs
- Silent, floppy, grunting, mottled, capillary refill over 2 seconds, non-blanching rash.
! Low blood pressure is late. A child who has stopped compensating is about to arrest.
''', 'ERC and Resuscitation Council UK paediatric guidelines, 2021; APLS', keywords: 'paediatric pediatric vital signs', tools: ['calc:paeds']),

  // ------------------------------------------------------ communication
  Sheet('sbar', 'Making a referral: SBAR', 'Talking and handing over', '''
# Have ready
- Notes, drug chart, latest observations, results. Know what you want before you ring.
# S  Situation
- Who you are, where you are, who the patient is, and the problem in one sentence.
- “I’m worried about…” and the early warning score.
# B  Background
- Admission reason and date, relevant history, treatment so far, resuscitation status.
# A  Assessment
- ABCDE findings and what you think is going on. It’s fine to say you don’t know.
# R  Recommendation
- Exactly what you want: advice, a review, a transfer. And by when.
- “What should I do in the meantime?”
# After
- Read back the advice. Note the name, the time and what was agreed.
''', 'NHS England SBAR communication tool', keywords: 'referral phone call isbar', tools: ['page:consults']),
  Sheet('ipass', 'Handing over: I-PASS', 'Talking and handing over', '''
Step | Say
I  Illness severity | Stable, watcher, or unstable
P  Patient summary | One line on why they’re here, what’s happened, the plan
A  Action list | What to do, by whom, by when
S  Situation awareness | What could go wrong, and what to do if it does
S  Synthesis by receiver | They say it back and ask questions
- Sickest first. Somewhere quiet. Written and spoken.
- I-PASS cut preventable adverse events by 30% in a nine-hospital study.
''', 'Starmer AJ, N Engl J Med 2014;371:1803', keywords: 'signout handoff', tools: ['page:handover']),
  Sheet('spikes', 'Breaking bad news: SPIKES', 'Talking and handing over', '''
# S  Setting
- Private, sitting down, phone off. Ask who they want with them.
# P  Perception
- “What have you been told so far?”
# I  Invitation
- “Would you like me to go through the results now?”
# K  Knowledge
- Give a warning: “I’m afraid it’s not the news we hoped for.” Then say it plainly, in small pieces. Then stop talking.
# E  Emotions
- Name it, allow silence. “I can see this is a shock.”
# S  Strategy and summary
- What happens next, who to call, when you’ll meet again. Check what they’ve understood.
- Write down what was said, and to whom.
''', 'Baile WF, Oncologist 2000;5:302', keywords: 'communication family'),
  Sheet('capacity', 'Consent and capacity', 'Talking and handing over', '''
# Capacity is for this decision, now. They must be able to
1. Understand the information.
2. Remember it long enough.
3. Weigh it up.
4. Tell you their decision, by any means.
- Assume they have it. Help them: glasses, hearing aid, interpreter, better time of day.
- An unwise choice isn’t a lack of capacity.
# Valid consent
- Informed, voluntary, given by someone with capacity. Cover the benefits, serious and common risks, alternatives, and doing nothing.
# If they lack it
- Is there an advance decision or a legal proxy? Otherwise act in their best interests, with the least restrictive option, and involve the family.
- Emergencies: treat to save life.
# Photos and recordings
- Ask, say what it’s for and who’ll see it, and record the answer. Consent can be withdrawn.
- Local law and hospital policy apply, including where images may be stored.
''', 'Mental Capacity Act 2005 (England and Wales); GMC Decision making and consent, 2020. The law differs elsewhere', keywords: 'ethics law photography'),
];

final sheetById = {for (final s in sheets) s.id: s};
