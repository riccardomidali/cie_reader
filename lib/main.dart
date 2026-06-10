import 'package:flutter/material.dart';

import 'navigation/document_reader_router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CieReaderApp());
}

class CieReaderApp extends StatelessWidget {
  const CieReaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'CIE Reader',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      routerConfig: DocumentReaderRouter.router,
    );
  }
}
