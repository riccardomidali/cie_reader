import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_mrz_scanner/flutter_mrz_scanner.dart' as ios_mrz;
import 'package:flutter_mrz_scanner_enhanced/flutter_mrz_scanner_enhanced.dart'
    as android_mrz;
import 'package:mrz_parser/mrz_parser.dart';

import '../models/passport_session.dart';
import 'passport_nfc_scan_screen.dart';
import 'passport_result_screen.dart';

class PassportMrzScanScreen extends StatefulWidget {
  final bool readPhotoDataGroup;

  const PassportMrzScanScreen({super.key, this.readPhotoDataGroup = false});

  @override
  State<PassportMrzScanScreen> createState() => _PassportMrzScanScreenState();
}

class _PassportMrzScanScreenState extends State<PassportMrzScanScreen> {
  android_mrz.MRZController? _androidController;
  ios_mrz.MRZController? _iosController;
  String _status = 'Inquadra le due righe MRZ in basso al passaporto';
  bool _processed = false;

  void _onAndroidControllerCreated(android_mrz.MRZController controller) {
    _androidController = controller;
    controller.onParsed = _onParsed;
    controller.onError = _onScannerError;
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
    _processed = true;
    _stopPreview();

    final session = PassportSession.fromMrzResult(
      result,
      mrzLines: _mrzLinesFromResult(result),
    );

    await _handlePassportSession(session);
  }

  Future<void> _handlePassportSession(PassportSession session) async {
    final proceedToNfc = await _showParsedDialog(session);
    if (!mounted) return;

    if (proceedToNfc == true) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (context) => PassportNfcScanScreen(
            session: session,
            readPhotoDataGroup: widget.readPhotoDataGroup,
          ),
        ),
      );
    } else if (proceedToNfc == false) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (context) => PassportResultScreen(session: session),
        ),
      );
    } else {
      _processed = false;
      _startPreview();
    }
  }

  void _onScannerError(String error) {
    if (!mounted || _processed) return;
    setState(() {
      _status = _mapScannerError(error);
    });
  }

  Future<bool?> _showParsedDialog(PassportSession session) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('MRZ riconosciuta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${session.firstName ?? ''} ${session.lastName ?? ''}'.trim(),
              ),
              const SizedBox(height: 8),
              Text('Documento: ${session.documentNumber ?? '-'}'),
              Text('Scadenza: ${_formatDate(session.dateOfExpiry)}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Riprova'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Mostra dati'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Leggi NFC'),
            ),
          ],
        );
      },
    );
  }

  List<String> _mrzLinesFromResult(MRZResult result) {
    final documentNumber = _mrz(
      result.documentNumber,
    ).padRight(9, '<').substring(0, 9);
    final birthDate = _yyMMdd(result.birthDate);
    final expiryDate = _yyMMdd(result.expiryDate);
    final personalNumber = _mrz(
      result.personalNumber,
    ).padRight(14, '<').substring(0, 14);
    final line2WithoutComposite =
        '$documentNumber${_checkDigit(documentNumber)}'
        '${_mrz(result.nationalityCountryCode).padRight(3, '<').substring(0, 3)}'
        '$birthDate${_checkDigit(birthDate)}'
        '${_sexMrz(result.sex)}'
        '$expiryDate${_checkDigit(expiryDate)}'
        '$personalNumber${_checkDigit(personalNumber)}';
    final compositeSource =
        line2WithoutComposite.substring(0, 10) +
        line2WithoutComposite.substring(13, 20) +
        line2WithoutComposite.substring(21, 43);

    final firstLine = _padRight44(
      '${_mrz(result.documentType).padRight(2, '<').substring(0, 2)}'
      '${_mrz(result.countryCode).padRight(3, '<').substring(0, 3)}'
      '${_mrzName(result.surnames)}<<${_mrzName(result.givenNames)}',
    );

    final secondLine = '$line2WithoutComposite${_checkDigit(compositeSource)}';

    return [firstLine, secondLine];
  }

  String _padRight44(String value) {
    final normalized = _mrz(value);
    if (normalized.length >= 44) {
      return normalized.substring(0, 44);
    }
    return normalized.padRight(44, '<');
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

  String _formatDate(DateTime? date) {
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year.toString().padLeft(4, '0')}';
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
      return 'MRZ non valida o incompleta. Allinea bene le due righe e riprova.';
    }
    return 'OCR MRZ non riuscito. Avvicina il passaporto e riprova.';
  }

  @override
  void dispose() {
    _stopPreview();
    super.dispose();
  }

  void _startPreview() {
    _androidController?.startPreview();
    _iosController?.startPreview();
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
        title: const Text('Scansiona passaporto'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: Platform.isIOS
          ? Stack(
              children: [
                ios_mrz.MRZScanner(
                  withOverlay: true,
                  onControllerCreated: _onIosControllerCreated,
                ),
                _ScannerStatus(status: _status),
              ],
            )
          : Stack(
              children: [
                android_mrz.MRZScanner(
                  withOverlay: true,
                  onControllerCreated: _onAndroidControllerCreated,
                ),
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
