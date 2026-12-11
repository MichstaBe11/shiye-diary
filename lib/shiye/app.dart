import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'home_page.dart';
import 'theme.dart';

class ShiyeApp extends StatelessWidget {
  const ShiyeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: '拾页日记',
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          ...GlobalMaterialLocalizations.delegates,
          FlutterQuillLocalizations.delegate,
        ],
        theme: shiyeTheme,
        home: const JournalHome(),
      );
}
