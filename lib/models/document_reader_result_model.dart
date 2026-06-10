import 'document_data_model.dart';

/// Supported document types returned by the reader.
enum DocumentReaderDocumentType { cie, passport }

/// Final immutable payload returned by a document reader flow.
abstract class DocumentReaderResultModel {
  /// Type of the document that produced this result.
  DocumentReaderDocumentType get documentType;

  /// Given names retained in the final payload.
  String? get firstName;

  /// Surname retained in the final payload.
  String? get lastName;

  /// Date of birth retained in the final payload.
  DateTime? get dateOfBirth;

  const DocumentReaderResultModel();
}

/// Final CIE payload.
class CieDocumentReaderResultModel extends DocumentReaderResultModel {
  @override
  DocumentReaderDocumentType get documentType => DocumentReaderDocumentType.cie;

  @override
  final String? firstName;

  @override
  final String? lastName;

  @override
  final DateTime? dateOfBirth;

  /// Italian tax code retained for CIE results.
  final String? taxCode;

  const CieDocumentReaderResultModel({
    this.firstName,
    this.lastName,
    this.dateOfBirth,
    this.taxCode,
  });

  factory CieDocumentReaderResultModel.fromData(CieDocumentDataModel data) {
    return CieDocumentReaderResultModel(
      firstName: data.firstName,
      lastName: data.lastName,
      dateOfBirth: data.dateOfBirth,
      taxCode: data.taxCode,
    );
  }
}

/// Final passport payload.
class PassportDocumentReaderResultModel extends DocumentReaderResultModel {
  @override
  DocumentReaderDocumentType get documentType =>
      DocumentReaderDocumentType.passport;

  @override
  final String? firstName;

  @override
  final String? lastName;

  @override
  final DateTime? dateOfBirth;

  const PassportDocumentReaderResultModel({
    this.firstName,
    this.lastName,
    this.dateOfBirth,
  });

  factory PassportDocumentReaderResultModel.fromData(
    PassportDocumentDataModel data,
  ) {
    return PassportDocumentReaderResultModel(
      firstName: data.firstName,
      lastName: data.lastName,
      dateOfBirth: data.dateOfBirth,
    );
  }
}
