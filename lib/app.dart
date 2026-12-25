import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import 'features/camera/camera_page.dart';

/// Lets the camera page release the camera while another page covers it.
final routeObserver = RouteObserver<ModalRoute<void>>();

class App extends StatelessWidget {
  const App({super.key, this.locale});

  /// Forces a language; the system language is used when null.
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: sanglimTheme(Brightness.light),
      darkTheme: sanglimTheme(Brightness.dark),
      navigatorObservers: [routeObserver],
      home: const CameraPage(),
    );
  }
}
