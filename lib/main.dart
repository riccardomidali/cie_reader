import 'package:flutter/material.dart';
import 'screens/can_scan_screen.dart';
import 'screens/cie_mrz_scan_screen.dart';
import 'screens/document_selection_page.dart';
import 'screens/nfc_scan_screen.dart';
import 'screens/passport_mrz_scan_screen.dart';
import 'screens/passport_nfc_scan_screen.dart';
import 'screens/passport_result_screen.dart';
import 'screens/result_screen.dart';
import 'models/cie_session.dart';
import 'models/passport_session.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      navigatorObservers: [routeObserver],
      initialRoute: '/',
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/':
            return MaterialPageRoute(
              builder: (_) => const DocumentSelectionPage(),
            );
          case '/can_scan':
            return MaterialPageRoute(builder: (_) => const CanScanScreen());
          case '/cie_mrz_scan':
            return MaterialPageRoute(builder: (_) => const CieMrzScanScreen());
          case '/cie_mrz_scan_enhanced':
            return MaterialPageRoute(builder: (_) => const CieMrzScanScreen());
          case '/nfc_scan':
            final session = settings.arguments as CieSession;
            return MaterialPageRoute(
              builder: (_) => NfcScanScreen(session: session),
            );
          case '/result':
            final session = settings.arguments as CieSession;
            return MaterialPageRoute(
              builder: (_) => ResultScreen(session: session),
            );
          case '/passport_mrz_scan':
            return MaterialPageRoute(
              builder: (_) => const PassportMrzScanScreen(),
            );
          case '/passport_mrz_scan_enhanced':
            return MaterialPageRoute(
              builder: (_) => const PassportMrzScanScreen(),
            );
          case '/passport_nfc_scan':
            final session = settings.arguments as PassportSession;
            return MaterialPageRoute(
              builder: (_) => PassportNfcScanScreen(session: session),
            );
          case '/passport_result':
            final session = settings.arguments as PassportSession;
            return MaterialPageRoute(
              builder: (_) => PassportResultScreen(session: session),
            );
          default:
            return MaterialPageRoute(
              builder: (_) => const DocumentSelectionPage(),
            );
        }
      },
    );
  }
}
