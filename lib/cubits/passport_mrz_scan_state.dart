import '../models/passport_scan_model.dart';

class PassportMrzScanState {
  final String status;
  final bool processed;
  final PassportScanModel? nfcScanModel;
  final int scanSession;

  const PassportMrzScanState({
    required this.status,
    required this.processed,
    required this.scanSession,
    this.nfcScanModel,
  });

  const PassportMrzScanState.initial()
    : status = 'Inquadra le due righe MRZ in basso al passaporto',
      processed = false,
      scanSession = 0,
      nfcScanModel = null;

  PassportMrzScanState copyWith({
    String? status,
    bool? processed,
    PassportScanModel? nfcScanModel,
    int? scanSession,
    bool clearNfcScanModel = false,
  }) {
    return PassportMrzScanState(
      status: status ?? this.status,
      processed: processed ?? this.processed,
      scanSession: scanSession ?? this.scanSession,
      nfcScanModel: clearNfcScanModel
          ? null
          : nfcScanModel ?? this.nfcScanModel,
    );
  }
}
