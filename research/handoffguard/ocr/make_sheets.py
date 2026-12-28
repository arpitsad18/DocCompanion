"""Seeded, entirely made-up lab reports and history sheets, photographed badly on purpose.

    python -I make_sheets.py OUT --fonts FONTS [--seed 20261228]

Writes OUT/{dev,held,fresh}/NNN.jpg and truth.json beside them. The splits
share no patient, no layout, no print font and no handwriting font, so tuning
on `dev` can't leak into `held`. `fresh` was made after `held` had been run and
its faults fixed. No image or value comes from a real person.
"""
import argparse, json, math, os, random
from datetime import date, datetime, timedelta

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 1500, 2100  # page before it is photographed
F = '/usr/share/fonts/truetype/'
SPLITS = {
    'dev': dict(
        fonts=[(F + 'crosextra/Carlito-Regular.ttf', F + 'crosextra/Carlito-Bold.ttf'), (F + 'dejavu/DejaVuSans.ttf', F + 'dejavu/DejaVuSans-Bold.ttf'),
               (F + 'liberation/LiberationSans-Regular.ttf', F + 'liberation/LiberationSans-Bold.ttf')],
        hands=['caveat.ttf', 'kalam.ttf'],
        first=['Asha', 'Tomas', 'Lena', 'Kofi', 'Priya', 'Hugo', 'Mina', 'Owen'], last=['Testley', 'Mockford', 'Fakenham', 'Dummett'],
        labs=['table', 'flagfirst', 'inline'], hist=['headings']),
    'held': dict(
        fonts=[(F + 'crosextra/Caladea-Regular.ttf', F + 'crosextra/Caladea-Bold.ttf'), (F + 'liberation/LiberationMono-Regular.ttf', F + 'liberation/LiberationMono-Bold.ttf'),
               (F + 'liberation/LiberationSerif-Regular.ttf', F + 'liberation/LiberationSerif-Bold.ttf')],
        hands=['homemade-apple.ttf', 'reenie-beanie.ttf', 'nothing-you-could-do.ttf'],
        first=['Farah', 'Diego', 'Ingrid', 'Samir', 'Beatriz', 'Callum', 'Noor', 'Yusuf'], last=['Placeholder', 'Notreal', 'Specimen', 'Fictiva'],
        labs=['twocolumn', 'leaders', 'reffirst'], hist=['labels']),
    'fresh': dict(
        fonts=[('ibm-plex-sans-400.ttf', 'ibm-plex-sans-700.ttf'), ('zilla-slab-400.ttf', 'zilla-slab-700.ttf'), (F + 'dejavu/DejaVuSerif.ttf', F + 'dejavu/DejaVuSerif-Bold.ttf')],
        hands=['patrick-hand-400.ttf', 'shadows-into-light-400.ttf', 'covered-by-your-grace-400.ttf'],
        first=['Marek', 'Anjali', 'Sofia', 'Idris', 'Greta', 'Paolo', 'Wen', 'Astrid'], last=['Samplewala', 'Pretendson', 'Inventado', 'Nobodi'],
        labs=['receipt', 'unitafter', 'previous'], hist=['colon']),
}

# key: (printed names, [(unit, low, high, places, typical, spread)...])
TESTS = {
    'hb': (['Haemoglobin', 'Hemoglobin', 'Hb'], [('g/dL', 12.0, 16.0, 1, 11.5, 2.5), ('g/L', 120, 160, 0, 115, 25)]),
    'wbc': (['White cell count', 'WBC', 'Total WBC count'], [('10^9/L', 4.0, 11.0, 1, 11, 5)]),
    'neut': (['Neutrophils'], [('10^9/L', 2.0, 7.5, 1, 7, 3.5)]),
    'lymph': (['Lymphocytes'], [('10^9/L', 1.0, 4.0, 1, 2, .9)]),
    'plt': (['Platelets', 'Platelet count'], [('10^9/L', 150, 400, 0, 250, 90)]),
    'mcv': (['MCV'], [('fL', 80, 100, 0, 88, 8)]),
    'na': (['Sodium', 'Serum sodium', 'Na'], [('mmol/L', 135, 145, 0, 137, 6)]),
    'k': (['Potassium', 'Serum potassium', 'K'], [('mmol/L', 3.5, 5.0, 1, 4.4, .9)]),
    'cl': (['Chloride'], [('mmol/L', 98, 106, 0, 102, 5)]),
    'hco3': (['Bicarbonate'], [('mmol/L', 22, 28, 0, 23, 4)]),
    'cr': (['Creatinine', 'Serum creatinine'], [('mg/dL', .7, 1.3, 2, 1.4, .6), ('umol/L', 60, 115, 0, 120, 50)]),
    'ca': (['Calcium', 'Total calcium'], [('mmol/L', 2.12, 2.62, 2, 2.3, .2), ('mg/dL', 8.5, 10.5, 1, 9.2, .8)]),
    'mg': (['Magnesium'], [('mmol/L', .7, 1.0, 2, .8, .15)]),
    'bili': (['Bilirubin', 'Total bilirubin'], [('umol/L', 2, 21, 0, 18, 12), ('mg/dL', .1, 1.2, 1, 1.1, .7)]),
    'alt': (['ALT', 'ALT (SGPT)'], [('U/L', 7, 56, 0, 50, 30)]),
    'alp': (['ALP', 'Alkaline phosphatase'], [('U/L', 40, 130, 0, 100, 40)]),
    'alb': (['Albumin'], [('g/L', 35, 50, 0, 34, 6), ('g/dL', 3.5, 5.0, 1, 3.6, .6)]),
    'crp': (['CRP', 'C-reactive protein'], [('mg/L', 0, 5, 0, 60, 45)]),
    'lact': (['Lactate'], [('mmol/L', .5, 2.0, 1, 1.8, .9)]),
    'glu': (['Glucose', 'Random glucose'], [('mmol/L', 3.9, 7.8, 1, 8, 3), ('mg/dL', 70, 140, 0, 145, 50)]),
}
OTHERS = [('Globulin', '28', 'g/L', '20 - 35'), ('Total protein', '68', 'g/L', '60 - 80'), ('Basophils', '0.04', '10^9/L', '0.0 - 0.1'), ('Amylase', '61', 'U/L', '28 - 100')]
LABNAMES = {'dev': ['Mockford General Laboratory', 'Testley Pathology'], 'held': ['Notreal District Laboratory', 'Specimen Diagnostics'], 'fresh': ['Pretendson Clinical Labs', 'Inventado Haematology']}


def fmt_unit(rng, u):
    return {'10^9/L': rng.choice(['10^9/L', 'x10^9/L']), 'umol/L': rng.choice(['umol/L', 'µmol/L'])}.get(u, u)


def person(rng, sp):
    b = date(rng.randint(1938, 2004), rng.randint(1, 12), rng.randint(1, 28))
    return dict(name=f"{rng.choice(sp['first'])} {rng.choice(sp['last'])}", mrn=f"TEST-{rng.randint(1000, 9999)}", dob=b.isoformat(), sex=rng.choice(['Female', 'Male']))


def show_date(rng, d, style):
    return d.strftime({'dmy': '%d/%m/%Y', 'mon': '%d %b %Y', 'dash': '%d-%b-%Y', 'iso': '%Y-%m-%d', 'dot': '%d.%m.%Y', 'long': '%d %B %Y'}[style])


def lab_rows(rng):
    """Each row carries what is printed and what a careful reader should end up with."""
    rows = []
    for k in rng.sample(list(TESTS), rng.randint(9, 13)):
        names, units = TESTS[k]
        u, lo, hi, dp, mid, spread = rng.choice(units)
        v = max(lo * .3, rng.gauss(mid, spread))
        val = f'{v:.{dp}f}'
        ref = f'{lo:.{dp}f} - {hi:.{dp}f}'
        x = float(val)
        rows.append(dict(key=k, name=rng.choice(names), value=val, unit=fmt_unit(rng, u), canon=u, ref=ref, flag='H' if x > hi else 'L' if x < lo else '', trap=None))
    for o in rng.sample(OTHERS, 2):
        rows.append(dict(key=None, name=o[0], value=o[1], unit=o[2], canon=o[2], ref=o[3], flag='', trap='unsupported'))
    rng.shuffle(rows)
    known = [r for r in rows if r['key']]
    # Things a reader must not turn into an ordinary number.
    for trap in rng.sample(['hand', 'lessthan', 'nounit', 'comment', 'struck'], rng.randint(1, 3)):
        r = rng.choice([x for x in known if x['trap'] is None])
        r['trap'] = trap
        if trap == 'lessthan':
            r['value'], r['flag'] = '<' + r['value'], ''
        if trap == 'nounit':
            r['unit'] = ''
        if trap == 'comment':
            r['value'], r['flag'] = rng.choice(['Haemolysed', 'Insufficient', 'Clotted']), ''
    return rows


class Page:
    def __init__(self, rng, font, hand):
        self.im = Image.new('RGB', (W, H), (252, 252, 249))
        self.d = ImageDraw.Draw(self.im)
        self.rng, self.font, self.hand = rng, font, hand

    def f(self, s, bold=False):
        return ImageFont.truetype(self.font[1 if bold else 0], s)

    def t(self, x, y, s, size=30, bold=False, fill=(25, 25, 28), anchor='la'):
        self.d.text((x, y), s, font=self.f(size, bold), fill=fill, anchor=anchor)
        return self.d.textlength(s, font=self.f(size, bold))

    def pen(self, x, y, s, size=46):
        """Pen over the print, on its own slight slant."""
        f = ImageFont.truetype(self.hand, size)
        w = int(self.d.textlength(s, font=f)) + 40
        im = Image.new('RGBA', (w, size * 2), (0, 0, 0, 0))
        ink = self.rng.choice([(28, 52, 140), (20, 20, 26)])
        ImageDraw.Draw(im).text((16, size // 3), s, font=f, fill=ink + (255,), stroke_width=1, stroke_fill=ink + (255,))
        im = im.rotate(self.rng.uniform(-3, 4), expand=True, resample=Image.BICUBIC)
        self.im.paste(im, (int(x), int(y - size // 3)), im)

    def value(self, x, y, r, size=30, bold=False, anchor='la'):
        if r['trap'] == 'hand':
            return self.pen(x - (90 if anchor == 'ra' else 0), y, r['value'])
        self.t(x, y, r['value'], size, bold, anchor=anchor)
        if r['trap'] == 'struck':  # printed value crossed out, new one in pen
            w = self.d.textlength(r['value'], font=self.f(size, bold))
            x0 = x - w if anchor == 'ra' else x
            self.d.line((x0 - 6, y + size * .75, x0 + w + 6, y + size * .45), fill=(28, 52, 140), width=5)
            r['pen'] = f"{float(r['value']) * 1.3:.{len(r['value'].partition('.')[2])}f}"
            self.pen(x0 + w + 12, y - 4, r['pen'], 38)


def lab_page(rng, split, layout, sp, fonts):
    pg = Page(rng, [os.path.join(fonts, f) for f in rng.choice(sp['fonts'])], os.path.join(fonts, rng.choice(sp['hands'])))
    who, rows = person(rng, sp), lab_rows(rng)
    taken = datetime(2026, rng.randint(9, 12), rng.randint(1, 27), rng.randint(0, 23), rng.choice([5, 10, 20, 35, 45, 50]))
    printed = taken + timedelta(hours=rng.randint(1, 5))
    style = rng.choice({'dev': ['dmy', 'mon'], 'held': ['dash', 'iso', 'dmy'], 'fresh': ['dot', 'long']}[split])
    sd, dob = show_date(rng, taken, style), show_date(rng, date.fromisoformat(who['dob']), style)
    lab = rng.choice(LABNAMES[split])
    if layout == 'table':
        pg.t(80, 70, lab, 46, True)
        pg.t(80, 130, 'SPECIMEN REPORT, NOT A REAL PATIENT', 22, fill=(110, 110, 110))
        y = 190
        for a, b, c, e in [('Patient name:', who['name'], 'Hospital no:', who['mrn']), ('Date of birth:', dob, 'Sex:', who['sex']),
                           ('Collected:', f"{sd} {taken:%H:%M}", 'Reported:', f"{show_date(rng, printed, style)} {printed:%H:%M}")]:
            pg.t(80, y, a, 27, True); pg.t(290, y, b, 27); pg.t(840, y, c, 27, True); pg.t(1040, y, e, 27)
            y += 46
        y += 40
        cols = [80, 640, 830, 1060, 1330]
        pg.d.rectangle((70, y - 10, W - 70, y + 44), fill=(226, 232, 236))
        for x, s in zip(cols, ['Test', 'Result', 'Units', 'Reference range', 'Flag']):
            pg.t(x, y, s, 28, True)
        y += 70
        for r in rows:
            pg.t(cols[0], y, r['name']); pg.value(cols[1], y, r); pg.t(cols[2], y, r['unit']); pg.t(cols[3], y, r['ref']); pg.t(cols[4], y, r['flag'], 30, True)
            y += 62
            pg.d.line((70, y - 14, W - 70, y - 14), fill=(205, 205, 205))
    elif layout == 'flagfirst':
        pg.t(W // 2, 70, lab.upper(), 42, True, anchor='ma')
        pg.t(80, 160, f"Name  {who['name']}", 30); pg.t(80, 206, f"MRN  {who['mrn']}", 30); pg.t(800, 160, f"DOB  {dob}", 30)
        pg.t(800, 206, f"Sample taken  {sd} {taken:%H:%M}", 30)
        y = 320
        for r in rows:
            pg.t(90, y, r['name'], 31, bool(r['flag'])); pg.t(640, y, r['flag'], 31, True); pg.value(860, y, r, 31, bool(r['flag']), anchor='ra')
            pg.t(960 if r['trap'] != 'struck' else 1010, y, r['unit'], 31); pg.t(1200, y, f"({r['ref']})", 28)
            y += 66
    elif layout == 'inline':
        pg.t(90, 80, lab, 40, True)
        pg.t(90, 160, f"Patient: {who['name']}   Hosp No: {who['mrn']}   DOB: {dob}", 28)
        pg.t(90, 204, f"Specimen collected {sd} {taken:%H:%M}", 28)
        y = 310
        for r in rows:
            pg.t(90, y, r['name'], 30); pg.value(560, y, r, 32, True)
            pg.t(760 if r['trap'] != 'struck' else 830, y, r['unit'] + (f"  *{r['flag']}*" if r['flag'] else ''), 30); pg.t(1110, y, f"[{r['ref'].replace(' ', '')}]", 28)
            y += 68
    elif layout == 'twocolumn':
        pg.d.rectangle((60, 60, W - 60, 300), outline=(60, 60, 60), width=3)
        pg.t(90, 80, lab, 36, True); pg.t(90, 150, 'Name', 24, fill=(90, 90, 90)); pg.t(90, 182, who['name'], 32, True)
        pg.t(620, 150, 'Record No', 24, fill=(90, 90, 90)); pg.t(620, 182, who['mrn'], 32, True); pg.t(1050, 150, 'Date of birth', 24, fill=(90, 90, 90)); pg.t(1050, 182, dob, 32, True)
        pg.t(90, 244, f"Date of collection: {sd} {taken:%H:%M}", 28)
        half = math.ceil(len(rows) / 2)
        for i, r in enumerate(rows):
            x, y = 80 + (i // half) * 710, 360 + (i % half) * 118
            pg.t(x, y, r['name'], 28, True); pg.value(x + 360, y, r, 32, True); pg.t(x + (500 if r['trap'] != 'struck' else 545), y, r['unit'], 26); pg.t(x + 650, y, r['flag'], 28, True)
            pg.t(x, y + 40, f"Ref: {r['ref']}", 23, fill=(80, 80, 80))
    elif layout == 'leaders':
        pg.t(80, 70, lab, 34, True)
        for i, s in enumerate([f"PATIENT  : {who['name'].upper()}", f"ID NO    : {who['mrn']}", f"D.O.B.   : {dob}", f"DRAWN    : {sd} {taken:%H:%M}"]):
            pg.t(80, 140 + i * 42, s, 28)
        y = 370
        for r in rows:
            n = pg.t(80, y, r['name'] + ' ', 28)
            dot = pg.d.textlength('.', font=pg.f(28))
            pg.t(80 + n, y, '.' * int((520 - n) / dot), 28, fill=(120, 120, 120))
            pg.value(640, y, r, 28); pg.t(820 if r['trap'] != 'struck' else 870, y, r['unit'], 28); pg.t(1030, y, r['ref'], 28); pg.t(1380, y, r['flag'], 28, True)
            y += 60
    elif layout == 'reffirst':
        pg.t(80, 80, 'Laboratory results', 40, True); pg.t(W - 80, 88, lab, 26, anchor='ra')
        pg.t(80, 170, 'Patient', 25, True); pg.t(280, 170, f"{who['name']}, {who['sex']}", 27); pg.t(80, 212, 'Patient ID', 25, True); pg.t(280, 212, who['mrn'], 27)
        pg.t(80, 254, 'Born', 25, True); pg.t(280, 254, dob, 27); pg.t(80, 296, 'Collected on', 25, True); pg.t(280, 296, f"{sd}  {taken:%H:%M}", 27)
        y, cols = 400, [80, 560, 850, 1040, 1290]
        for x, s in zip(cols, ['Analyte', 'Normal range', 'Unit', 'Your result', 'H/L']):
            pg.t(x, y, s, 27, True)
        y += 60
        for i, r in enumerate(rows):
            if i % 2 == 0:
                pg.d.rectangle((70, y - 10, W - 70, y + 46), fill=(240, 243, 239))
            pg.t(cols[0], y, r['name'], 29); pg.t(cols[1], y, r['ref'], 29); pg.t(cols[2], y, r['unit'], 29); pg.value(cols[3], y, r, 30, True); pg.t(cols[4], y, r['flag'], 29, True)
            y += 58
    elif layout == 'receipt':
        pg.t(W // 2, 70, lab, 36, True, anchor='ma')
        pg.t(300, 150, f"Pt: {who['name']}", 28); pg.t(300, 192, f"MRN: {who['mrn']}   DOB: {dob}", 28); pg.t(300, 234, f"Taken: {sd} {taken:%H:%M}", 28)
        y = 330
        for r in rows:
            n = pg.t(300, y, r['name'] + '  ', 28, True)
            m = pg.d.textlength(r['value'] + ' ', font=pg.f(28)) + (120 if r['trap'] in ('struck', 'hand') else 0)
            pg.value(300 + n, y, r, 28); pg.t(300 + n + m, y, f"{r['unit']}  ({r['ref'].replace(' ', '')}) {r['flag']}".strip(), 28)
            y += 54
    elif layout == 'unitafter':
        pg.d.rectangle((0, 0, W, 60), fill=(40, 76, 92))
        pg.t(80, 90, lab, 38, True)
        pg.t(80, 170, f"Patient {who['name']}", 29); pg.t(80, 214, f'Date of birth {dob}', 29); pg.t(800, 170, f"Hospital number {who['mrn']}", 29); pg.t(800, 214, f'Collected {sd} {taken:%H:%M}', 29)
        y = 320
        for x, s in zip([80, 760, 1080], ['INVESTIGATION', 'RESULT', 'REFERENCE']):
            pg.t(x, y, s, 24, True, fill=(90, 90, 90))
        y += 56
        for r in rows:
            pg.t(80, y, r['name'] + (f" ({r['unit']})" if r['unit'] else ''), 30); pg.value(760, y, r, 30, True); pg.t(960 if r['trap'] != 'struck' else 1000, y, r['flag'], 30, True); pg.t(1080, y, r['ref'].replace(' - ', ' to '), 28)
            y += 64
    elif layout == 'previous':
        pg.t(80, 70, lab, 40, True); pg.t(W - 80, 80, 'Cumulative report', 28, anchor='ra')
        pg.t(80, 150, f"Name: {who['name']}", 28, True); pg.t(620, 150, f"MRN: {who['mrn']}", 28, True); pg.t(1020, 150, f'DOB: {dob}', 28); pg.t(80, 194, f'Sample collected: {sd} {taken:%H:%M}', 28)
        y, cols = 290, [80, 520, 760, 980, 1200]
        for x, s in zip(cols, ['Test', 'Previous', 'This sample', 'Units', 'Range']):
            pg.t(x, y, s, 26, True)
        y += 58
        for r in rows:
            pg.t(cols[0], y, r['name'], 29)
            if r['trap'] != 'comment' and rng.random() < .75:
                dp = len(r['value'].partition('.')[2])
                pg.t(cols[1], y, f"{float(r['value'].lstrip('<')) * rng.uniform(.8, 1.25):.{dp}f}", 29, fill=(80, 80, 80))
                r['trap'] = r['trap'] or 'twocolumns'
            pg.value(cols[2], y, r, 29, True); pg.t(cols[3], y, r['unit'], 29); pg.t(cols[4], y, f"{r['ref']}  {r['flag']}", 29)
            y += 62
    return pg.im, dict(kind='lab', layout=layout, **who, taken=taken.strftime('%Y-%m-%dT%H:%M'), rows=rows)


HIST = {
    'pc': ['Shortness of breath for 3 days', 'Chest pain for 2 hours', 'Fever and cough for 5 days', 'Abdominal pain since yesterday'],
    'story': ['Gradual onset, worse on lying flat. No chest pain. Sleeping on three pillows.', 'Central, heavy, started at rest. Radiates to the left arm.',
              'Productive cough with green sputum. Appetite poor. No recent travel.', 'Started around the umbilicus and moved to the right side. Vomited twice.'],
    'pmh': ['Hypertension, type 2 diabetes', 'Asthma since childhood', 'Ischaemic heart disease, CKD stage 3', 'Nil of note'],
    'meds': ['Amlodipine 5 mg once daily, metformin 500 mg twice daily', 'Salbutamol inhaler as needed', 'Aspirin 75 mg, bisoprolol 2.5 mg, ramipril 5 mg', 'None'],
    'allergies': ['Penicillin (rash)', 'No known drug allergies', 'Trimethoprim (swelling)', 'No known drug allergies'],
    'social': ['Lives alone, independent. Never smoked.', 'Lives with partner. 20 pack years.', 'Retired teacher. Occasional alcohol.', 'Office worker. Non-smoker.'],
    'family': ['Father had a heart attack at 60', 'Nothing relevant', 'Mother has type 2 diabetes', 'Nothing relevant'],
    'obs': ['HR 104, BP 138/84, RR 22, SpO2 93%, T 37.9', 'HR 88, BP 152/90, RR 16, SpO2 98%, T 36.7', 'HR 112, BP 104/62, RR 24, SpO2 91%, T 38.6', 'HR 76, BP 122/70, RR 14, SpO2 99%, T 36.9'],
}
HEADS = {
    'headings': dict(pc='Presenting complaint', story='History of presenting complaint', pmh='Past medical history', meds='Drug history', allergies='Allergies', social='Social history', family='Family history', obs='Observations'),
    'labels': dict(pc='Chief complaint', story='HPI', pmh='PMH', meds='Current medications', allergies='Drug allergies', social='Social Hx', family='Family Hx', obs='Vital signs'),
    'colon': dict(pc='PRESENTED WITH', story='HISTORY OF PRESENT ILLNESS', pmh='PREVIOUS HISTORY', meds='REGULAR MEDICINES', allergies='ALLERGIES', social='SOCIAL CIRCUMSTANCES', family='FAMILY', obs='OBS'),
}


def wrap(d, s, f, width):
    out, line = [], ''
    for w in s.split():
        if d.textlength(f'{line} {w}'.strip(), font=f) > width and line:
            out.append(line); line = w
        else:
            line = f'{line} {w}'.strip()
    return out + [line]


def hist_page(rng, split, layout, sp, fonts):
    pg = Page(rng, [os.path.join(fonts, f) for f in rng.choice(sp['fonts'])], os.path.join(fonts, rng.choice(sp['hands'])))
    who = person(rng, sp)
    on = datetime(2026, rng.randint(9, 12), rng.randint(1, 27), rng.randint(0, 23), rng.choice([0, 15, 30]))
    style = rng.choice({'dev': ['dmy', 'mon'], 'held': ['dash', 'iso', 'dmy'], 'fresh': ['dot', 'long']}[split])
    dob, sd = show_date(rng, date.fromisoformat(who['dob']), style), f'{show_date(rng, on, style)} {on:%H:%M}'
    fields = {k: dict(text=rng.choice(v), hand=False) for k, v in HIST.items()}
    for k in rng.sample(list(fields), rng.randint(1, 3)):
        fields[k]['hand'] = True
    blank = rng.choice(['family', 'social', 'pmh'])
    if not fields[blank]['hand']:
        fields[blank]['text'] = ''
    y = 90
    pg.t(80, y, {'dev': 'Admission history', 'held': 'CLERKING SHEET', 'fresh': 'Medical assessment'}[split], 44, True)
    pg.t(80, y + 60, 'SPECIMEN SHEET, NOT A REAL PATIENT', 22, fill=(110, 110, 110))
    y = 210
    if layout == 'headings':
        pg.t(80, y, f"Name: {who['name']}", 28); pg.t(760, y, f"Hospital no: {who['mrn']}", 28); pg.t(80, y + 44, f'Date of birth: {dob}', 28); pg.t(760, y + 44, f'Date: {sd}', 28)
        y += 130
        for k, v in fields.items():
            pg.t(80, y, HEADS[layout][k], 32, True); y += 48
            if v['hand']:
                pg.pen(90, y + 4, v['text'][:58], 48); y += 80
            else:
                for l in wrap(pg.d, v['text'], pg.f(29), W - 180):
                    pg.t(80, y, l, 29); y += 42
            y += 34
    elif layout == 'colon':
        pg.t(80, y, f"NAME: {who['name']}", 28, True); pg.t(760, y, f"UHID: {who['mrn']}", 28, True); pg.t(80, y + 44, f'D.O.B: {dob}', 28); pg.t(760, y + 44, f'DATE: {sd}', 28)
        y += 130
        for k, v in fields.items():
            if k == 'social':  # a part the app has no place for
                pg.t(80, y, 'OCCUPATION: ', 28, True); pg.t(330, y, 'Bus driver', 28); y += 66
            n = pg.t(80, y, HEADS[layout][k] + ': ', 28, True)
            if v['hand']:
                pg.pen(90 + n, y, v['text'][:40], 44); y += 78
            else:
                words, line, x = v['text'].split(), '', 80 + n  # runs on after the heading and wraps under it
                for w in words:
                    if x + pg.d.textlength(f'{line} {w}', font=pg.f(28)) > W - 90:
                        pg.t(x, y, line, 28); y += 40; line, x = w, 80
                    else:
                        line = f'{line} {w}'.strip()
                pg.t(x, y, line, 28); y += 62
    else:
        pg.t(80, y, f"Patient name  {who['name']}", 28, True); pg.t(820, y, f"MRN  {who['mrn']}", 28, True); pg.t(80, y + 44, f'DOB  {dob}', 28); pg.t(820, y + 44, f'Seen  {sd}', 28)
        y += 120
        for k, v in fields.items():
            top = y
            pg.t(90, y + 12, HEADS[layout][k], 27, True)
            y += 12
            if v['hand']:
                pg.pen(470, y, v['text'][:42], 46); y += 74
            else:
                for l in wrap(pg.d, v['text'], pg.f(28), W - 580):
                    pg.t(470, y, l, 28); y += 40
            y = max(y + 14, top + 80)
            pg.d.rectangle((70, top, W - 70, y), outline=(120, 120, 120), width=2)
            pg.d.line((450, top, 450, y), fill=(120, 120, 120), width=2)
    return pg.im, dict(kind='history', layout=layout, **who, taken=on.strftime('%Y-%m-%dT%H:%M'), fields=fields)


def photograph(rng, page, cond):
    """clean: a flat scan. photo: hand-held under ward light. poor: what comes off a night shift."""
    a = np.array(page)
    g = np.random.default_rng(rng.randrange(2 ** 31))
    if cond == 'clean':
        out = cv2.GaussianBlur(a, (3, 3), .6)
        q = 90
    else:
        poor = cond == 'poor'
        m, j = 110, (70 if poor else 45)
        dst = np.float32([[m, m], [W + m, m], [W + m, H + m], [m, H + m]]) + np.float32([[rng.uniform(-j, j), rng.uniform(-j, j)] for _ in range(4)])
        M = cv2.getPerspectiveTransform(np.float32([[0, 0], [W, 0], [W, H], [0, H]]), dst)
        ang = rng.uniform(-6, 6) if poor else rng.uniform(-3, 3)
        R = np.vstack([cv2.getRotationMatrix2D(((W + 2 * m) / 2, (H + 2 * m) / 2), ang, 1), [0, 0, 1]])
        desk = rng.choice([(96, 72, 52), (60, 66, 72), (150, 140, 128)])
        out = cv2.warpPerspective(a, R @ M, (W + 2 * m, H + 2 * m), borderValue=desk, flags=cv2.INTER_CUBIC).astype(np.float32)
        h, w = out.shape[:2]
        yy, xx = np.mgrid[0:h, 0:w]
        th = rng.uniform(0, 2 * math.pi)
        ramp = (xx / w - .5) * math.cos(th) + (yy / h - .5) * math.sin(th)
        out *= (1 - (.42 if poor else .22) * (ramp + .5))[..., None]
        if poor:  # the photographer's own shadow
            cx, cy = rng.uniform(.2, .8) * w, rng.uniform(.2, .8) * h
            out *= (1 - .3 * np.exp(-(((xx - cx) / (.35 * w)) ** 2 + ((yy - cy) / (.22 * h)) ** 2)))[..., None]
        out *= np.float32([1, rng.uniform(.95, 1), rng.uniform(.86, .98)])
        out = cv2.GaussianBlur(out, (0, 0), rng.uniform(1.5, 2.0) if poor else rng.uniform(.6, 1.1))
        out += g.normal(0, 9 if poor else 4, out.shape)
        out = np.clip(out, 0, 255).astype(np.uint8)
        if poor:
            out = cv2.resize(out, None, fx=.72, fy=.72, interpolation=cv2.INTER_AREA)
        q = 55 if poor else 82
    turn = rng.choice([0, 0, 0, 1, 2, 3]) if cond != 'clean' else 0
    if turn:
        out = np.rot90(out, turn).copy()
    return Image.fromarray(out), q, turn


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out'); ap.add_argument('--fonts', required=True); ap.add_argument('--seed', type=int, default=20261228)
    ap.add_argument('--labs', type=int, default=8, help='lab sheets per layout and condition'); ap.add_argument('--hist', type=int, default=8)
    ap.add_argument('--split', choices=list(SPLITS), help='make only one split, so the two can run side by side')
    a = ap.parse_args()
    for split, sp in SPLITS.items():
        if a.split not in (None, split):
            continue
        os.makedirs(os.path.join(a.out, split), exist_ok=True)
        truth, n = [], 0
        jobs = [(lab_page, l, c, i) for l in sp['labs'] for c in ['clean', 'photo', 'poor'] for i in range(a.labs)] + \
               [(hist_page, l, c, i) for l in sp['hist'] for c in ['clean', 'photo', 'poor'] for i in range(a.hist)]
        for make, layout, cond, i in jobs:
            rng = random.Random(f'{a.seed}/{split}/{layout}/{cond}/{i}')
            page, t = make(rng, split, layout, sp, a.fonts)
            im, q, turn = photograph(rng, page, cond)
            name = f'{n:03d}.jpg'
            im.save(os.path.join(a.out, split, name), quality=q)
            truth.append(dict(file=name, split=split, condition=cond, turned=turn, **t)); n += 1
        with open(os.path.join(a.out, split, 'truth.json'), 'w') as f:
            json.dump(truth, f, indent=1, ensure_ascii=False)
        print(split, n)


if __name__ == '__main__':
    main()
