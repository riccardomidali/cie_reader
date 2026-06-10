/// Base type for document data read from NFC data groups.
abstract class DocumentDataModel {
  const DocumentDataModel();
}

/// CIE personal data retained by the reader.
class CieDocumentDataModel extends DocumentDataModel {
  /// Given names read from DG1 or DG11.
  String? firstName;

  /// Surname read from DG1 or DG11.
  String? lastName;

  /// Date of birth read from DG1 or DG11.
  DateTime? dateOfBirth;

  /// Italian tax code read from DG11.
  String? taxCode;

  CieDocumentDataModel({
    this.firstName,
    this.lastName,
    this.dateOfBirth,
    this.taxCode,
  });
}

/// Passport personal data retained by the reader.
class PassportDocumentDataModel extends DocumentDataModel {
  /// Given names read from NFC DG1.
  String? firstName;

  /// Surname read from NFC DG1.
  String? lastName;

  /// Date of birth read from NFC DG1.
  DateTime? dateOfBirth;

  PassportDocumentDataModel({this.firstName, this.lastName, this.dateOfBirth});
}
