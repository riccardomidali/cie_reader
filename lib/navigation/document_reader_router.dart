import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/cie_scan_model.dart';
import '../models/document_reader_result_model.dart';
import '../models/passport_scan_model.dart';
import '../screens/cie_mrz_scan_screen.dart';
import '../screens/document_selection_page.dart';
import '../screens/nfc_scan_screen.dart';
import '../screens/passport_mrz_scan_screen.dart';
import '../screens/passport_result_screen.dart';
import '../screens/result_screen.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

class DocumentReaderRouteNames {
  static const selection = 'document-reader-selection';
  static const cieMrzScan = 'document-reader-cie-mrz-scan';
  static const cieNfcScan = 'document-reader-cie-nfc-scan';
  static const cieResult = 'document-reader-cie-result';
  static const passportMrzScan = 'document-reader-passport-mrz-scan';
  static const passportNfcScan = 'document-reader-passport-nfc-scan';
  static const passportResult = 'document-reader-passport-result';

  const DocumentReaderRouteNames._();
}

class DocumentReaderRouter {
  static final GoRouter router = GoRouter(
    initialLocation: '/',
    observers: [routeObserver],
    routes: [
      GoRoute(
        path: '/',
        name: DocumentReaderRouteNames.selection,
        builder: (context, state) => const DocumentSelectionPage(),
        routes: [
          GoRoute(
            path: 'cie/mrz',
            name: DocumentReaderRouteNames.cieMrzScan,
            builder: (context, state) => const CieMrzScanScreen(),
          ),
          GoRoute(
            path: 'cie/nfc',
            name: DocumentReaderRouteNames.cieNfcScan,
            builder: (context, state) => _withExtra<CieScanModel>(
              state,
              (scanModel) => NfcScanScreen(scanModel: scanModel),
            ),
          ),
          GoRoute(
            path: 'cie/result',
            name: DocumentReaderRouteNames.cieResult,
            builder: (context, state) =>
                _withExtra<CieDocumentReaderResultModel>(
                  state,
                  (result) => ResultScreen(result: result),
                ),
          ),
          GoRoute(
            path: 'passport/mrz',
            name: DocumentReaderRouteNames.passportMrzScan,
            builder: (context, state) => const PassportMrzScanScreen(),
          ),
          GoRoute(
            path: 'passport/nfc',
            name: DocumentReaderRouteNames.passportNfcScan,
            builder: (context, state) => _withExtra<PassportScanModel>(
              state,
              (scanModel) => NfcScanScreen(scanModel: scanModel),
            ),
          ),
          GoRoute(
            path: 'passport/result',
            name: DocumentReaderRouteNames.passportResult,
            builder: (context, state) =>
                _withExtra<PassportDocumentReaderResultModel>(
                  state,
                  (result) => PassportResultScreen(result: result),
                ),
          ),
        ],
      ),
    ],
  );

  const DocumentReaderRouter._();

  static Widget _withExtra<T>(
    GoRouterState state,
    Widget Function(T extra) builder,
  ) {
    final extra = state.extra;
    if (extra is T) return builder(extra);
    return const DocumentSelectionPage();
  }
}

class DocumentReaderNavigation {
  const DocumentReaderNavigation._();

  static void openSelection(BuildContext context) {
    context.goNamed(DocumentReaderRouteNames.selection);
  }

  static void openCieMrzScan(BuildContext context) {
    context.goNamed(DocumentReaderRouteNames.cieMrzScan);
  }

  static void openPassportMrzScan(BuildContext context) {
    context.goNamed(DocumentReaderRouteNames.passportMrzScan);
  }

  static void openCieNfcScan(BuildContext context, CieScanModel scanModel) {
    context.goNamed(DocumentReaderRouteNames.cieNfcScan, extra: scanModel);
  }

  static void openPassportNfcScan(
    BuildContext context,
    PassportScanModel scanModel,
  ) {
    context.goNamed(DocumentReaderRouteNames.passportNfcScan, extra: scanModel);
  }

  static void openCieResult(
    BuildContext context,
    CieDocumentReaderResultModel result,
  ) {
    context.goNamed(DocumentReaderRouteNames.cieResult, extra: result);
  }

  static void openPassportResult(
    BuildContext context,
    PassportDocumentReaderResultModel result,
  ) {
    context.goNamed(DocumentReaderRouteNames.passportResult, extra: result);
  }

  static void openDocumentResult(
    BuildContext context,
    DocumentReaderResultModel result,
  ) {
    if (result is CieDocumentReaderResultModel) {
      openCieResult(context, result);
      return;
    }
    if (result is PassportDocumentReaderResultModel) {
      openPassportResult(context, result);
    }
  }
}
