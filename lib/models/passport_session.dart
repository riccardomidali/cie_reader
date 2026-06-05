import 'package:mrz_parser/mrz_parser.dart';

import 'document_session.dart';

/// Mutable session containing passport MRZ data and parsed chip data.
class PassportSession extends DocumentSession {
  /// TD3 MRZ lines used both for display and BAC key derivation.
  final List<String> mrzLines;

  /// Raw MRZ text joined with newlines.
  final String rawMrz;

  /// MRZ document type.
  String? documentType;

  /// MRZ issuing state.
  String? issuingState;

  /// MRZ document number.
  String? documentNumber;

  /// MRZ nationality code.
  String? nationality;

  /// MRZ surname.
  String? lastName;

  /// MRZ given names.
  String? firstName;

  /// MRZ gender marker, usually `M` or `F`.
  String? gender;

  /// MRZ date of birth.
  DateTime? dateOfBirth;

  /// MRZ expiry date.
  DateTime? dateOfExpiry;

  /// MRZ personal number.
  String? personalNumber;

  /// MRZ optional data.
  String? optionalData;

  /// Last NFC error, if the chip read failed.
  String? nfcError;

  /// Whether an NFC read has been attempted.
  bool nfcAttempted = false;

  /// Whether the NFC read completed successfully.
  bool nfcCompleted = false;

  /// Error captured while reading or parsing DG1.
  String? dg1Error;

  /// Error captured while reading or parsing DG11.
  String? dg11Error;

  /// DG11 raw full name value.
  String? fullName;

  /// Surname extracted from [fullName].
  String? fullLastName;

  /// Given names extracted from [fullName].
  String? fullFirstName;

  /// DG11 date of birth, usually in `CCYYMMDD` format when present.
  String? fullDateOfBirth;

  /// DG11 place of birth.
  String? placeOfBirth;

  /// DG11 address.
  String? address;

  PassportSession({
    required this.mrzLines,
    required this.rawMrz,
    this.documentType,
    this.issuingState,
    this.documentNumber,
    this.nationality,
    this.lastName,
    this.firstName,
    this.gender,
    this.dateOfBirth,
    this.dateOfExpiry,
    this.personalNumber,
    this.optionalData,
  });

  factory PassportSession.fromMrzResult(
    MRZResult result, {
    required List<String> mrzLines,
  }) {
    return PassportSession(
      mrzLines: List.unmodifiable(mrzLines),
      rawMrz: mrzLines.join('\n'),
      documentType: _clean(result.documentType),
      issuingState: _clean(result.countryCode),
      documentNumber: _clean(result.documentNumber),
      nationality: _clean(result.nationalityCountryCode),
      lastName: _clean(result.surnames),
      firstName: _clean(result.givenNames),
      gender: _sexCode(result.sex),
      dateOfBirth: result.birthDate,
      dateOfExpiry: result.expiryDate,
      personalNumber: _clean(result.personalNumber),
      optionalData: _clean(result.personalNumber2),
    );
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

  /// Updates parsed MRZ fields from a scanner result.
  void updateFromMrzResult(MRZResult result, {List<String>? sourceLines}) {
    documentType = _clean(result.documentType);
    issuingState = _clean(result.countryCode);
    documentNumber = _clean(result.documentNumber);
    nationality = _clean(result.nationalityCountryCode);
    lastName = _clean(result.surnames);
    firstName = _clean(result.givenNames);
    gender = _sexCode(result.sex);
    dateOfBirth = result.birthDate;
    dateOfExpiry = result.expiryDate;
    personalNumber = _clean(result.personalNumber);
    optionalData = _clean(result.personalNumber2);
  }

  static String? _clean(String? value) {
    final cleaned = value?.replaceAll('<', '').trim();
    return cleaned == null || cleaned.isEmpty ? null : cleaned;
  }

  static String? _sexCode(Sex sex) {
    switch (sex) {
      case Sex.male:
        return 'M';
      case Sex.female:
        return 'F';
      case Sex.none:
        return null;
    }
  }
}
