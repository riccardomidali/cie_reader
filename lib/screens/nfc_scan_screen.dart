import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubits/nfc_scan_cubit.dart';
import '../cubits/nfc_scan_state.dart';
import '../models/document_data_model.dart';
import '../models/document_scan_model.dart';
import '../models/passport_scan_model.dart';
import '../navigation/document_reader_router.dart';
import '../widgets/nfc_read_progress_view.dart';

class NfcScanScreen extends StatelessWidget {
  final DocumentScanModel<DocumentDataModel> scanModel;

  const NfcScanScreen({super.key, required this.scanModel});

  static const _fullProgressSteps = [
    NfcProgressStep(icon: Icons.nfc, label: 'Documento rilevato'),
    NfcProgressStep(icon: Icons.lock, label: 'Accesso sicuro'),
    NfcProgressStep(icon: Icons.badge, label: 'Dati principali'),
    NfcProgressStep(icon: Icons.list_alt, label: 'Dati aggiuntivi'),
    NfcProgressStep(icon: Icons.done_all, label: 'Completamento'),
  ];

  static const _passportProgressSteps = [
    NfcProgressStep(icon: Icons.nfc, label: 'Documento rilevato'),
    NfcProgressStep(icon: Icons.lock, label: 'Accesso sicuro'),
    NfcProgressStep(icon: Icons.badge, label: 'Dati principali'),
    NfcProgressStep(icon: Icons.done_all, label: 'Completamento'),
  ];

  static List<NfcProgressStep> _progressStepsFor(
    DocumentScanModel<DocumentDataModel> scanModel,
  ) {
    return scanModel is PassportScanModel
        ? _passportProgressSteps
        : _fullProgressSteps;
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => NfcScanCubit(scanModel: scanModel)..start(),
      child: _NfcScanView(progressSteps: _progressStepsFor(scanModel)),
    );
  }
}

class _NfcScanView extends StatelessWidget {
  final List<NfcProgressStep> progressSteps;

  const _NfcScanView({required this.progressSteps});

  @override
  Widget build(BuildContext context) {
    return BlocListener<NfcScanCubit, NfcScanState>(
      listenWhen: (previous, current) => previous.result != current.result,
      listener: (context, state) {
        final result = state.result;
        if (result == null) return;

        DocumentReaderNavigation.openDocumentResult(context, result);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Leggi chip NFC'),
          backgroundColor: Colors.blue.shade800,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              DocumentReaderNavigation.openSelection(context);
            },
          ),
        ),
        body: BlocBuilder<NfcScanCubit, NfcScanState>(
          builder: (context, state) {
            if (state.loading && state.documentDetected) {
              return NfcReadProgressView(
                title: 'Documento rilevato',
                status: state.status,
                currentStep: state.currentStep,
                steps: progressSteps,
              );
            }

            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (state.loading)
                      const CircularProgressIndicator()
                    else
                      const Icon(Icons.nfc, size: 80, color: Colors.blue),
                    const SizedBox(height: 32),
                    Text(
                      state.status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18),
                    ),
                    if (!state.loading) ...[
                      const SizedBox(height: 32),
                      ElevatedButton(
                        onPressed: context.read<NfcScanCubit>().start,
                        child: const Text('Riprova NFC'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
