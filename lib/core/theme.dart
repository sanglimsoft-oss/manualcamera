import 'package:flutter/material.dart';

/// The color this app is recognized by. Everything else is shared by all apps.
const appSeed = Color(0xFF6B5B3E);

ThemeData appTheme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: appSeed,
    brightness: brightness,
  ),
);
