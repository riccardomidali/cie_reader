import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubits/cie_mrz_scan_cubit.dart';
import '../cubits/cie_mrz_scan_state.dart';
import '../navigation/document_reader_router.dart';
import '../widgets/mrz_camera_scanner.dart';

class CieMrzScanScreen extends StatelessWidget {
  const CieMrzScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => CieMrzScanCubit(),
      child: const _CieMrzScanView(),
    );
  }
}

class _CieMrzScanView extends StatelessWidget {
  const _CieMrzScanView();

  @override
  Widget build(BuildContext context) {
    return BlocListener<CieMrzScanCubit, CieMrzScanState>(
      listenWhen: (previous, current) =>
          previous.nfcScanModel != current.nfcScanModel,
      listener: (context, state) async {
        final scanModel = state.nfcScanModel;
        if (scanModel == null) return;

        // Attende la corretta chiusura della fotocamera prima di avviare
        // la lettura NFC.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!context.mounted) return;

        DocumentReaderNavigation.openCieNfcScan(context, scanModel);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('Scansiona MRZ CIE'),
          backgroundColor: Colors.blue.shade800,
          foregroundColor: Colors.white,
        ),
        body: Builder(
          builder: (context) {
            final cubit = context.read<CieMrzScanCubit>();
            final status = BlocBuilder<CieMrzScanCubit, CieMrzScanState>(
              buildWhen: (previous, current) =>
                  previous.status != current.status,
              builder: (context, state) => _ScannerStatus(status: state.status),
            );
            final camera = BlocBuilder<CieMrzScanCubit, CieMrzScanState>(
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
