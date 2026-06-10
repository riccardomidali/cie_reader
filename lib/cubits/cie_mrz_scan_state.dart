import '../models/cie_scan_model.dart';

class CieMrzScanState {
  final String status;
  final bool processed;
  final CieScanModel? nfcScanModel;
  final int scanSession;

  const CieMrzScanState({
    required this.status,
    required this.processed,
    required this.scanSession,
    this.nfcScanModel,
  });

  const CieMrzScanState.initial()
    : status = 'Inquadra le tre righe MRZ sul retro della CIE',
      processed = false,
      scanSession = 0,
      nfcScanModel = null;

  CieMrzScanState copyWith({
    String? status,
    bool? processed,
    CieScanModel? nfcScanModel,
    int? scanSession,
  }) {
    return CieMrzScanState(
      status: status ?? this.status,
      processed: processed ?? this.processed,
      scanSession: scanSession ?? this.scanSession,
      nfcScanModel: nfcScanModel ?? this.nfcScanModel,
    );
  }
}
