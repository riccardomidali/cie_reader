import 'package:cie_reader/screens/result_screen.dart';
import 'package:flutter/material.dart';
import '../models/cie_session.dart';
import '../services/nfc_service.dart';
import '../widgets/nfc_read_progress_view.dart';

class NfcScanScreen extends StatefulWidget {
  final CieSession session;
  final bool readPhotoDataGroup;

  const NfcScanScreen({
    super.key,
    required this.session,
    this.readPhotoDataGroup = false,
  });

  @override
  State<NfcScanScreen> createState() => _NfcScanScreenState();
}

class _NfcScanScreenState extends State<NfcScanScreen> {
  late final NfcService _nfcService;
  String _status = 'Avvicina la CIE al telefono';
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
      _status = 'Avvicina la CIE al telefono';
    });
    _nfcService.readCie(
      session: widget.session,
      onStatus: (msg) {
        if (!mounted) return;
        setState(() => _updateProgressFromStatus(msg));
      },
      onSuccess: (session) {
        if (!mounted) return;
        //Navigator.pushReplacementNamed(context, '/result', arguments: session);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (context) => ResultScreen(session: session),
          ),
        );
      },
      onError: (err) {
        if (!mounted) return;
        setState(() {
          _status = 'Errore: $err';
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
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            Navigator.pop<bool>(context, true);
          },
        ),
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
                        onPressed: () {
                          Navigator.pop<bool>(context, true);
                        },
                        child: const Text('Riprova'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
