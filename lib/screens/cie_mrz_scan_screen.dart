import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_mrz_scanner/flutter_mrz_scanner.dart' as ios_mrz;
import 'package:flutter_mrz_scanner_enhanced/flutter_mrz_scanner_enhanced.dart' as android_mrz;
import 'package:mrz_parser/mrz_parser.dart';

import '../models/cie_session.dart';
import 'nfc_scan_screen.dart';

class CieMrzScanScreen extends StatefulWidget {
  final bool readPhotoDataGroup;

  const CieMrzScanScreen({super.key, this.readPhotoDataGroup = false});

  @override
  State<CieMrzScanScreen> createState() => _CieMrzScanScreenState();
}

class _CieMrzScanScreenState extends State<CieMrzScanScreen> {
  android_mrz.MRZController? _androidController;
  ios_mrz.MRZController? _iosController;
  String _status = 'Inquadra le tre righe MRZ sul retro della CIE';
  bool _processed = false;

  void _onAndroidControllerCreated(android_mrz.MRZController controller) {
    _androidController = controller;
    controller.onDetection = _onDetection;
    controller.onParsed = _onParsed;
    controller.onError = _onScannerError;
    controller.onParsingFailed = _onParsingFailed;
    controller.startPreview();
  }

  void _onIosControllerCreated(ios_mrz.MRZController controller) {
    _iosController = controller;
    controller.onParsed = _onParsed;
    controller.onError = _onScannerError;
    controller.startPreview();
  }

  Future<void> _onParsed(MRZResult result) async {
    if (_processed || !mounted) return;
    if (!_isCieResult(result)) {
      setState(() {
        _status = 'MRZ rilevata ma non sembra una CIE italiana.';
      });
      return;
    }

    _processed = true;
    _stopPreview();

    final mrzLines = _td1LinesFromResult(result);
    final session = CieSession.fromMrz(mrzLines: mrzLines);
    debugPrint('CIE MRZ enhanced scanner:\n${session.rawMrz}');
    setState(() {
      _status = 'MRZ riconosciuta, avvio lettura NFC...';
    });
    await _goToNfc(session);
  }

  Future<void> _goToNfc(CieSession session) async {
    // Delay from camera closing to let NFC start without hitches
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (context) => NfcScanScreen(session: session, readPhotoDataGroup: widget.readPhotoDataGroup),
      ),
    );
  }

  void _onScannerError(String error) {
    if (!mounted || _processed) return;
    setState(() {
      _status = _mapScannerError(error);
    });
  }

  void _onDetection() {
    if (!mounted || _processed) return;
    setState(() {
      _status = 'MRZ rilevata, controllo dati...';
    });
  }

  void _onParsingFailed() {
    if (!mounted || _processed) return;
    setState(() {
      _status = 'MRZ rilevata ma non valida. Riallinea le tre righe.';
    });
  }

  bool _isCieResult(MRZResult result) {
    final documentType = result.documentType.toUpperCase();
    final countryCode = result.countryCode.toUpperCase();
    return countryCode == 'ITA' &&
        (documentType == 'I' ||
            documentType == 'ID' ||
            documentType == 'C' ||
            documentType.startsWith('I') ||
            documentType.startsWith('C'));
  }

  List<String> _td1LinesFromResult(MRZResult result) {
    final documentType = _padRight(_mrz(result.documentType), 2);
    final countryCode = _padRight(_mrz(result.countryCode), 3);
    final documentNumber = _padRight(_mrz(result.documentNumber), 9);
    final birthDate = _yyMMdd(result.birthDate);
    final expiryDate = _yyMMdd(result.expiryDate);
    final nationality = _padRight(_mrz(result.nationalityCountryCode), 3);
    final optionalData1 = _padRight(_mrz(result.personalNumber), 15);
    final optionalData2 = _padRight(_mrz(result.personalNumber2 ?? ''), 11);

    final line1 =
        '$documentType$countryCode$documentNumber'
        '${_checkDigit(documentNumber)}$optionalData1';
    final line2WithoutComposite =
        '$birthDate${_checkDigit(birthDate)}'
        '${_sexMrz(result.sex)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$nationality$optionalData2';
    final compositeSource =
        '$documentNumber${_checkDigit(documentNumber)}'
        '$optionalData1'
        '$birthDate${_checkDigit(birthDate)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$optionalData2';
    final line2 = '$line2WithoutComposite${_checkDigit(compositeSource)}';
    final line3 = _padRight('${_mrzName(result.surnames)}<<${_mrzName(result.givenNames)}', 30);

    return [line1.substring(0, 30), line2.substring(0, 30), line3.substring(0, 30)];
  }

  String _padRight(String value, int length) {
    if (value.length >= length) return value.substring(0, length);
    return value.padRight(length, '<');
  }

  String _mrzName(String value) {
    return _mrz(value).replaceAll(RegExp(r'\s+'), '<');
  }

  String _mrz(String value) {
    return value.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9<]'), '<');
  }

  String _sexMrz(Sex sex) {
    switch (sex) {
      case Sex.male:
        return 'M';
      case Sex.female:
        return 'F';
      case Sex.none:
        return '<';
    }
  }

  String _yyMMdd(DateTime date) {
    return '${(date.year % 100).toString().padLeft(2, '0')}'
        '${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}';
  }

  String _checkDigit(String value) {
    const weights = [7, 3, 1];
    var sum = 0;
    for (var i = 0; i < value.length; i++) {
      sum += _mrzCharValue(value.codeUnitAt(i)) * weights[i % weights.length];
    }
    return '${sum % 10}';
  }

  int _mrzCharValue(int codeUnit) {
    if (codeUnit >= 48 && codeUnit <= 57) return codeUnit - 48;
    if (codeUnit >= 65 && codeUnit <= 90) return codeUnit - 55;
    return 0;
  }

  String _mapScannerError(String error) {
    final lower = error.toLowerCase();
    if (lower.contains('permission')) {
      return 'Permesso fotocamera non concesso. Abilitalo dalle impostazioni e riprova.';
    }
    if (lower.contains('denied') || lower.contains('cameraaccess')) {
      return 'Permesso fotocamera non concesso. Abilitalo dalle impostazioni e riprova.';
    }
    if (lower.contains('invalid') || lower.contains('parse')) {
      return 'MRZ non valida o incompleta. Allinea bene le tre righe e riprova.';
    }
    return 'OCR MRZ non riuscito. Avvicina la CIE e riprova.';
  }

  @override
  void dispose() {
    _stopPreview();
    super.dispose();
  }

  void _stopPreview() {
    _androidController?.stopPreview();
    _iosController?.stopPreview();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scansiona MRZ CIE'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: Platform.isIOS
          ? Stack(
              children: [
                ios_mrz.MRZScanner(withOverlay: true, onControllerCreated: _onIosControllerCreated),
                _ScannerStatus(status: _status),
              ],
            )
          : Stack(
              children: [
                android_mrz.MRZScanner(withOverlay: true, onControllerCreated: _onAndroidControllerCreated),
                _ScannerStatus(status: _status),
              ],
            ),
    );
  }
}

class _ScannerStatus extends StatelessWidget {
  final String status;
  const _ScannerStatus({required this.status});
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
      ),
    );
  }
}
