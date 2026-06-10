import '../models/cie_scan_model.dart';
import '../models/document_data_model.dart';
import '../models/document_reader_result_model.dart';
import '../models/document_scan_model.dart';
import '../models/passport_scan_model.dart';

class NfcScanState {
  final String status;
  final bool loading;
  final bool documentDetected;
  final int currentStep;
  final DocumentReaderResultModel? result;

  const NfcScanState({
    required this.status,
    required this.loading,
    required this.documentDetected,
    required this.currentStep,
    this.result,
  });

  factory NfcScanState.initial(DocumentScanModel<DocumentDataModel> scanModel) {
    return NfcScanState(
      status: _initialStatus(scanModel),
      loading: false,
      documentDetected: false,
      currentStep: 0,
    );
  }

  NfcScanState copyWith({
    String? status,
    bool? loading,
    bool? documentDetected,
    int? currentStep,
    DocumentReaderResultModel? result,
    bool clearResult = false,
  }) {
    return NfcScanState(
      status: status ?? this.status,
      loading: loading ?? this.loading,
      documentDetected: documentDetected ?? this.documentDetected,
      currentStep: currentStep ?? this.currentStep,
      result: clearResult ? null : result ?? this.result,
    );
  }

  static String _initialStatus(DocumentScanModel<DocumentDataModel> scanModel) {
    return switch (scanModel) {
      CieScanModel() => 'Avvicina la CIE al telefono',
      PassportScanModel() => 'Avvicina il passaporto al telefono',
      _ => 'Avvicina il documento al telefono',
    };
  }
}
