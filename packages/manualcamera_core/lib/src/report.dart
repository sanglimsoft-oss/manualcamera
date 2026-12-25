import 'lens.dart';
import 'scales.dart';

/// One row of the compatibility table. Null cells mean "not supported".
class CompatRow {
  const CompatRow(this.label, this.cells);

  final CompatField label;
  final List<String?> cells;
}

enum CompatField { level, facing, lens, shutter, iso, focus, kelvin, ev, raw }

List<CompatRow> compatRows(List<LensInfo> lenses) {
  String? span(Range? r, String Function(double) f) =>
      r == null ? null : '${f(r.min)} – ${f(r.max)}';
  String? cell(CompatField field, LensInfo l) => switch (field) {
        CompatField.level => l.level,
        CompatField.facing => l.facing.name,
        CompatField.lens => [
            l.kind.name,
            if (l.focalLength != null)
              '${l.focalLength!.toStringAsFixed(1)} mm',
            if (l.aperture != null) 'f/${l.aperture!.toStringAsFixed(1)}',
          ].join(' '),
        CompatField.shutter => span(l.shutterNs, formatShutter),
        CompatField.iso => span(l.iso, (v) => '${v.round()}'),
        CompatField.focus => span(l.focus, (v) => formatFocus(v, l.focusUnit)),
        CompatField.kelvin => span(l.kelvin, (v) => '${v.round()} K'),
        CompatField.ev => span(l.ev, formatEv),
        CompatField.raw => l.raw ? 'DNG' : null,
      };
  return [
    for (final field in CompatField.values)
      CompatRow(field, [for (final l in lenses) cell(field, l)]),
  ];
}

/// Tab-separated text of the table, for the clipboard.
String compatText(
  List<LensInfo> lenses, {
  required String Function(CompatField) label,
  required String unsupported,
}) =>
    [
      ['', for (final l in lenses) l.id].join('\t'),
      for (final row in compatRows(lenses))
        [label(row.label), for (final c in row.cells) c ?? unsupported]
            .join('\t'),
    ].join('\n');
