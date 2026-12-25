import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await PrefsStore.open();
  final prefs = await store.load();
  runApp(
    ProviderScope(
      overrides: [
        prefsStoreProvider.overrideWithValue(store),
        initialPrefsProvider.overrideWithValue(prefs),
      ],
      child: const App(),
    ),
  );
}
