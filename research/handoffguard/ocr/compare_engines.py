"""Which local engine reads printed report fields best? Development split only.

    python compare_engines.py ENGINE SHEETS OUT.json   (v6 | v4 | en3 | tesseract)

Pages are turned upright first and every engine gets one thread, so this
compares reading, not page-orientation handling. A field counts only if the
exact printed string is one of the engine's text runs, or a whole-word part of
one, after removing spaces and folding the two micro signs together.
"""
import json, os, re, subprocess, sys, time
import cv2, numpy as np

engine, sheets, out = sys.argv[1:4]
sys.path[:0] = [p for p in sys.argv[4:]]


def norm(s):
    return re.sub(r'\s+', '', s).replace('μ', 'µ').replace('×', 'x')


def reader():
    if engine == 'tesseract':
        def f(im):
            ok, b = cv2.imencode('.png', im)
            r = subprocess.run(['tesseract', 'stdin', 'stdout', '--psm', '6', '-l', 'eng'], input=b.tobytes(), capture_output=True, env={**os.environ, 'OMP_THREAD_LIMIT': '1'})
            return r.stdout.decode().splitlines()
        return f
    if engine == 'v6':
        from rapidocr import RapidOCR
        e = RapidOCR(params={'EngineConfig.onnxruntime.intra_op_num_threads': 1, 'Global.use_cls': False, 'Global.log_level': 'error'})
        return lambda im: list(e(im).txts or [])
    from rapidocr_onnxruntime import RapidOCR
    kw = dict(intra_op_num_threads=1)
    if engine == 'en3':
        m = os.environ['EN3']
        kw.update(det_model_path=f'{m}/en_PP-OCRv3_det_infer.onnx', rec_model_path=f'{m}/en_PP-OCRv3_rec_infer.onnx', rec_keys_path=f'{m}/en_dict.txt')
    e = RapidOCR(**kw)
    return lambda im: [x[1] for x in (e(im, use_cls=False)[0] or [])]


read = reader()
rows = []
for t in json.load(open(f'{sheets}/dev/truth.json')):
    if t['kind'] != 'lab' or int(t['file'][:3]) % 2:
        continue
    im = np.rot90(cv2.imread(f"{sheets}/dev/{t['file']}"), -t['turned']).copy()
    t0 = time.time(); lines = read(im); dt = time.time() - t0
    text = [norm(x) for x in lines]
    def has(s):
        s = re.escape(norm(s))
        return any(re.search(rf'(?<![0-9.]){s}(?![0-9]|\.[0-9])', x) for x in text)
    f = {'name': [t['name']], 'record number': [t['mrn']],
         'value': [r['value'] for r in t['rows'] if r['trap'] in (None, 'nounit', 'unsupported')],
         'decimal value': [r['value'] for r in t['rows'] if r['trap'] in (None, 'nounit', 'unsupported') and '.' in r['value']],
         'less-than value': [r['value'] for r in t['rows'] if r['trap'] == 'lessthan'],
         'unit': [r['unit'] for r in t['rows'] if r['unit']], 'range': [r['ref'] for r in t['rows']], 'test name': [r['name'] for r in t['rows']]}
    rows.append(dict(file=t['file'], condition=t['condition'], seconds=round(dt, 2), fields={k: [sum(map(has, v)), len(v)] for k, v in f.items()}, lines=lines))
json.dump(dict(engine=engine, rows=rows), open(out, 'w'), ensure_ascii=False, indent=0)
for c in ['clean', 'photo', 'poor']:
    r = [x for x in rows if x['condition'] == c]
    print(engine, c, f"{np.median([x['seconds'] for x in r]):.1f}s", {k: f"{sum(x['fields'][k][0] for x in r)}/{sum(x['fields'][k][1] for x in r)}" for k in r[0]['fields']})
