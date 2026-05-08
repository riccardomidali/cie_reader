import 'package:flutter/material.dart';
import 'screens/can_scan_screen.dart';
import 'screens/nfc_scan_screen.dart';
import 'screens/result_screen.dart';
import 'models/cie_session.dart';

final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CieReaderApp());
}

class CieReaderApp extends StatelessWidget {
  const CieReaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CIE Reader',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue), useMaterial3: true),
      navigatorObservers: [routeObserver],
      initialRoute: '/',
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/':
          case '/can_scan':
            return MaterialPageRoute(builder: (_) => const CanScanScreen());
          case '/nfc_scan':
            final session = settings.arguments as CieSession;
            return MaterialPageRoute(builder: (_) => NfcScanScreen(session: session));
          case '/result':
            final session = settings.arguments as CieSession;
            return MaterialPageRoute(builder: (_) => ResultScreen(session: session));
          default:
            return MaterialPageRoute(builder: (_) => const CanScanScreen());
        }
      },
    );
  }
}
