import 'package:flutter/material.dart';

import '../models/passport_session.dart';
import '../services/nfc_service.dart';
import 'passport_result_screen.dart';

class PassportNfcScanScreen extends StatefulWidget {
  final PassportSession session;

  const PassportNfcScanScreen({super.key, required this.session});

  @override
  State<PassportNfcScanScreen> createState() => _PassportNfcScanScreenState();
}

class _PassportNfcScanScreenState extends State<PassportNfcScanScreen> {
  String _status = 'Avvicina il passaporto al telefono';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _startNfc();
  }

  void _startNfc() {
    setState(() {
      _loading = true;
      _status = 'Avvicina il passaporto al telefono';
    });

    NfcService().readPassport(
      session: widget.session,
      onStatus: (message) {
        if (!mounted) return;
        setState(() => _status = message);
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

  void _showMrzOnlyResult() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (context) => PassportResultScreen(session: widget.session),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Leggi chip NFC'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: Center(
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
