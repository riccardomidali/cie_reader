import 'package:cie_reader/screens/result_screen.dart';
import 'package:flutter/material.dart';
import '../models/cie_session.dart';
import '../services/nfc_service.dart';

class NfcScanScreen extends StatefulWidget {
  final CieSession session;
  const NfcScanScreen({super.key, required this.session});

  @override
  State<NfcScanScreen> createState() => _NfcScanScreenState();
}

class _NfcScanScreenState extends State<NfcScanScreen> {
  String _status = 'Avvicina la CIE al telefono';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _startNfc();
  }

  void _startNfc() {
    setState(() => _loading = true);
    NfcService().readCie(
      session: widget.session,
      onStatus: (msg) => setState(() => _status = msg),
      onSuccess: (session) {
        //Navigator.pushReplacementNamed(context, '/result', arguments: session);
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (context) => ResultScreen(session: session),
          ),
        );
      },
      onError: (err) {
        setState(() {
          _status = 'Errore: $err';
          _loading = false;
        });
      },
    );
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
