import 'document_data_model.dart';
import 'document_reader_result_model.dart';
import 'document_scan_model.dart';

/// Temporary mutable scan state for the CIE MRZ scan and NFC read flow.
class CieScanModel extends DocumentScanModel<CieDocumentDataModel> {
  /// TD1 MRZ lines used for BAC.
  final List<String> mrzLines;

  CieScanModel.fromMrz({required List<String> mrzLines})
    : mrzLines = List.unmodifiable(mrzLines),
      super(data: CieDocumentDataModel());

  /// MRZ information string used by BAC key derivation.
  String get mrzKeySeedText {
    if (mrzLines.length < 3 ||
        mrzLines[0].length < 30 ||
        mrzLines[1].length < 30) {
      throw StateError('MRZ TD1 incompleta per derivare la chiave BAC');
    }

    final line1 = mrzLines[0];
    final line2 = mrzLines[1];
    return line1.substring(5, 15) +
        line2.substring(0, 7) +
        line2.substring(8, 15);
  }

  /// Builds the immutable result returned to callers.
  CieDocumentReaderResultModel toResult() {
    return CieDocumentReaderResultModel.fromData(data);
  }
}
