import 'package:flutter/widgets.dart';

extension Tr on BuildContext {
  bool get isKorean => Localizations.localeOf(this).languageCode == 'ko';

  /// Picks the English or Korean text for the current locale.
  String tr(String en, String ko) => isKorean ? ko : en;
}
