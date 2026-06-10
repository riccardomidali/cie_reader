import 'document_data_model.dart';

/// Temporary mutable state shared by CIE and passport scan flows.
///
/// Scan models contain access data needed to reach the chip plus the NFC data
/// retained for the final result. They are intentionally separate from the
/// immutable result model.
abstract class DocumentScanModel<T extends DocumentDataModel> {
  /// Personal data read from NFC data groups.
  final T data;

  DocumentScanModel({required this.data});
}
