import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubits/passport_mrz_scan_cubit.dart';
import '../cubits/passport_mrz_scan_state.dart';
import '../navigation/document_reader_router.dart';
import '../widgets/mrz_camera_scanner.dart';

class PassportMrzScanScreen extends StatelessWidget {
  const PassportMrzScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => PassportMrzScanCubit(),
      child: const _PassportMrzScanView(),
    );
  }
}

class _PassportMrzScanView extends StatelessWidget {
  const _PassportMrzScanView();

  @override
  Widget build(BuildContext context) {
    return BlocListener<PassportMrzScanCubit, PassportMrzScanState>(
      listenWhen: (previous, current) =>
          previous.nfcScanModel != current.nfcScanModel,
      listener: (context, state) async {
        final nfcScanModel = state.nfcScanModel;
        if (nfcScanModel == null) return;

        // Attende la corretta chiusura della fotocamera prima di avviare
        // la lettura NFC.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!context.mounted) return;

        DocumentReaderNavigation.openPassportNfcScan(context, nfcScanModel);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('Scansiona passaporto'),
          backgroundColor: Colors.blue.shade800,
          foregroundColor: Colors.white,
        ),
        body: Builder(
          builder: (context) {
            final cubit = context.read<PassportMrzScanCubit>();
            final status =
                BlocBuilder<PassportMrzScanCubit, PassportMrzScanState>(
                  buildWhen: (previous, current) =>
                      previous.status != current.status,
                  builder: (context, state) =>
                      _ScannerStatus(status: state.status),
                );
            final camera =
                BlocBuilder<PassportMrzScanCubit, PassportMrzScanState>(
                  buildWhen: (previous, current) =>
                      previous.scanSession != current.scanSession ||
                      previous.processed != current.processed,
                  builder: (context, state) {
                    if (state.processed) {
                      return const SizedBox.expand();
                    }

                    return MrzCameraScanner(
                      key: ValueKey(state.scanSession),
                      indicatorColor: Colors.blue.shade800,
                      onDetectedText: cubit.handleDetectedText,
                    );
                  },
                );

            return Stack(children: [camera, status]);
          },
        ),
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
