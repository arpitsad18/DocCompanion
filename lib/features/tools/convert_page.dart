import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';
import 'calc.dart' show fmt;

/// [a] × factor + offset = [b].
class Conversion {
  const Conversion(this.name, this.a, this.b, this.factor, {this.offset = 0, this.keywords = ''});
  final String name, a, b, keywords;
  final double factor, offset;
  double toB(double x) => x * factor + offset;
  double toA(double x) => (x - offset) / factor;
}

const conversions = <Conversion>[
  Conversion('Glucose', 'mg/dL', 'mmol/L', .0555, keywords: 'sugar'),
  Conversion('Creatinine', 'mg/dL', 'μmol/L', 88.4),
  Conversion('BUN to urea', 'mg/dL BUN', 'mmol/L', .357),
  Conversion('Urea', 'mg/dL urea', 'mmol/L', .1665),
  Conversion('Bilirubin', 'mg/dL', 'μmol/L', 17.1),
  Conversion('Haemoglobin', 'g/dL', 'g/L', 10),
  Conversion('Albumin, total protein', 'g/dL', 'g/L', 10),
  Conversion('Calcium', 'mg/dL', 'mmol/L', .2495),
  Conversion('Magnesium', 'mg/dL', 'mmol/L', .4114),
  Conversion('Phosphate', 'mg/dL', 'mmol/L', .3229),
  Conversion('Cholesterol', 'mg/dL', 'mmol/L', .02586, keywords: 'ldl hdl'),
  Conversion('Triglycerides', 'mg/dL', 'mmol/L', .01129),
  Conversion('Uric acid', 'mg/dL', 'μmol/L', 59.48, keywords: 'urate gout'),
  Conversion('Iron', 'μg/dL', 'μmol/L', .1791),
  Conversion('Lactate', 'mg/dL', 'mmol/L', .111),
  Conversion('Ammonia', 'μg/dL', 'μmol/L', .5872),
  Conversion('Cortisol', 'μg/dL', 'nmol/L', 27.59),
  Conversion('Thyroxine, free', 'ng/dL', 'pmol/L', 12.87, keywords: 't4'),
  Conversion('Vitamin D (25-OH)', 'ng/mL', 'nmol/L', 2.496),
  Conversion('Vitamin B12', 'pg/mL', 'pmol/L', .7378),
  Conversion('Paracetamol level', 'μg/mL', 'μmol/L', 6.62, keywords: 'acetaminophen'),
  Conversion('Digoxin', 'ng/mL', 'nmol/L', 1.281),
  Conversion('HbA1c', '%', 'mmol/mol', 10.929, offset: -23.5),
  Conversion('Gas pressure', 'mmHg', 'kPa', .13332, keywords: 'pco2 po2'),
  Conversion('Airway pressure', 'cmH₂O', 'mmHg', .7356, keywords: 'cvp csf'),
  Conversion('Temperature', '°C', '°F', 1.8, offset: 32),
  Conversion('Weight', 'kg', 'lb', 2.2046),
  Conversion('Height', 'cm', 'in', .3937),
];

class ConvertPage extends StatefulWidget {
  const ConvertPage({super.key});
  @override
  State<ConvertPage> createState() => _ConvertPageState();
}

class _ConvertPageState extends State<ConvertPage> {
  Conversion _c = conversions.first;
  final _a = TextEditingController(), _b = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  static String _show(double v) => fmt(v, v.abs() >= 100 ? 1 : (v.abs() >= 1 ? 2 : 3));

  void _edit(bool left, String t) {
    final v = double.tryParse(t.trim().replaceAll(',', '.'));
    (left ? _b : _a).text = v == null ? '' : _show(left ? _c.toB(v) : _c.toA(v));
  }

  @override
  Widget build(BuildContext context) {
    final hits = conversions.where((c) => '${c.name} ${c.keywords} ${c.a} ${c.b}'.toLowerCase().contains(_q)).toList();
    Widget box(TextEditingController c, String unit, bool left) => Expanded(
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            style: context.t.mono(24, weight: 700),
            decoration: InputDecoration(labelText: unit),
            onChanged: (t) => _edit(left, t),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Unit converter')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_c.name, style: context.t.heading),
              const SizedBox(height: 12),
              Row(children: [
                box(_a, _c.a, true),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Icon(Icons.swap_horiz, color: context.dc.ink2)),
                box(_b, _c.b, false),
              ]),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Find a test or unit', prefixIcon: Icon(Icons.search)),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: PageList(top: 12, children: [
            RowGroup(children: [
              for (final c in hits)
                RowItem(
                  title: c.name,
                  subtitle: '${c.a} to ${c.b}',
                  trailing: c == _c ? Icon(Icons.check, color: context.dc.primary) : null,
                  onTap: () => setState(() {
                    _c = c;
                    _a.clear();
                    _b.clear();
                  }),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}
