import 'dart:convert';
import 'dart:typed_data';

/// RFC 4180, with a BOM so Excel reads it as UTF-8, and cells that a
/// spreadsheet would run as a formula defused.
Uint8List csvBytes(List<List<Object?>> rows) {
  String cell(Object? v) {
    var s = v?.toString() ?? '';
    if (v is! num && RegExp(r'^[=+\-@\t\r]').hasMatch(s)) s = "'$s";
    return RegExp(r'[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(rows.map((r) => r.map(cell).join(',')).join('\r\n'))]);
}
