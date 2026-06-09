import 'package:flutter/material.dart';

import '../models/passport_session.dart';
import '../services/nfc_service.dart';
import '../widgets/nfc_read_progress_view.dart';
import 'passport_result_screen.dart';

class PassportNfcScanScreen extends StatefulWidget {
  final PassportSession session;
  final bool readPhotoDataGroup;

  const PassportNfcScanScreen({
    super.key,
    required this.session,
    this.readPhotoDataGroup = false,
  });

  @override
  State<PassportNfcScanScreen> createState() => _PassportNfcScanScreenState();
}

class _PassportNfcScanScreenState extends State<PassportNfcScanScreen> {
  late final NfcService _nfcService;
  String _status = 'Avvicina il passaporto al telefono';
  bool _loading = false;
  bool _documentDetected = false;
  int _currentStep = 0;

  static const _progressSteps = [
    NfcProgressStep(icon: Icons.nfc, label: 'Documento rilevato'),
    NfcProgressStep(icon: Icons.lock, label: 'Accesso sicuro'),
    NfcProgressStep(icon: Icons.badge, label: 'Dati principali'),
    NfcProgressStep(icon: Icons.list_alt, label: 'Dati aggiuntivi'),
    NfcProgressStep(icon: Icons.done_all, label: 'Completamento'),
  ];

  @override
  void initState() {
    super.initState();
    _nfcService = NfcService(readPhotoDataGroup: widget.readPhotoDataGroup);
    _startNfc();
  }

  void _startNfc() {
    setState(() {
      _loading = true;
      _documentDetected = false;
      _currentStep = 0;
      _status = 'Avvicina il passaporto al telefono';
    });

    _nfcService.readPassport(
      session: widget.session,
      onStatus: (message) {
        if (!mounted) return;
        setState(() => _updateProgressFromStatus(message));
      },
      onSuccess: (session) {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (context) => PassportResultScreen(session: session),
          ),
        );
      },
      onError: (error) {
        if (!mounted) return;
        widget.session.nfcError = error;
        setState(() {
          _status = 'Errore: $error';
          _loading = false;
        });
      },
    );
  }

  void _updateProgressFromStatus(String message) {
    _status = message;
    _documentDetected = _documentDetected || _isReadingStatus(message);
    _currentStep = _stepFromStatus(message);
  }

  bool _isReadingStatus(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('rilevat') ||
        normalized.contains('preparazione') ||
        normalized.contains('pace') ||
        normalized.contains('bac') ||
        normalized.contains('accesso') ||
        normalized.contains('dg1') ||
        normalized.contains('dati aggiuntivi') ||
        normalized.contains('foto');
  }

  int _stepFromStatus(String message) {
    final normalized = message.toLowerCase();
    if (normalized.contains('lettura completata')) {
      return 4;
    }
    if (normalized.contains('dati aggiuntivi')) {
      return 3;
    }
    if (normalized.contains('dg1')) {
      return 2;
    }
    if (normalized.contains('pace') ||
        normalized.contains('bac') ||
        normalized.contains('accesso') ||
        normalized.contains('aid')) {
      return 1;
    }
    return 0;
  }

  void _showMrzOnlyResult() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (context) => PassportResultScreen(session: widget.session),
      ),
    );
  }

  @override
  void dispose() {
    _nfcService.stopSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Leggi chip NFC'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: _loading && _documentDetected
          ? NfcReadProgressView(
              title: 'Documento rilevato',
              status: _status,
              currentStep: _currentStep,
              steps: _progressSteps,
            )
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_loading)
                      const CircularProgressIndicator()
                    else
                      const Icon(Icons.nfc, size: 80, color: Colors.blue),
                    const SizedBox(height: 32),
                    Text(
                      _status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18),
                    ),
                    if (!_loading) ...[
                      const SizedBox(height: 32),
                      ElevatedButton(
                        onPressed: _startNfc,
                        child: const Text('Riprova NFC'),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _showMrzOnlyResult,
                        child: const Text('Mostra dati MRZ'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
