import 'document_data_model.dart';
import 'document_reader_result_model.dart';
import 'document_scan_model.dart';

/// Temporary mutable scan state for the passport MRZ scan and NFC read flow.
class PassportScanModel extends DocumentScanModel<PassportDocumentDataModel> {
  /// TD3 MRZ lines used for BAC key derivation.
  final List<String> mrzLines;

  PassportScanModel({required List<String> mrzLines})
    : mrzLines = List.unmodifiable(mrzLines),
      super(data: PassportDocumentDataModel());

  factory PassportScanModel.fromMrzLines({required List<String> mrzLines}) {
    return PassportScanModel(mrzLines: mrzLines);
  }

  /// MRZ information string used by BAC key derivation.
  String get bacKeySeedText {
    if (mrzLines.length < 2 || mrzLines[1].length < 44) {
      throw StateError('MRZ TD3 incompleta per derivare la chiave BAC');
    }

    final line2 = mrzLines[1];
    return line2.substring(0, 10) +
        line2.substring(13, 20) +
        line2.substring(21, 28);
  }

  /// Builds the immutable result returned to callers.
  PassportDocumentReaderResultModel toResult() {
    return PassportDocumentReaderResultModel.fromData(data);
  }
}
