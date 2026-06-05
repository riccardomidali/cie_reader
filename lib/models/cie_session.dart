import 'document_session.dart';

/// Access key type used to establish secure messaging with a CIE chip.
enum CieAccessKeyType {
  /// PACE uses the six-digit Card Access Number.
  can,

  /// BAC uses MRZ information from the TD1 lines.
  mrz,
}

/// Mutable session containing CIE input and parsed chip data.
class CieSession extends DocumentSession {
  /// Access key used by the NFC authentication step.
  final CieAccessKeyType accessKeyType;

  /// Card Access Number used for PACE.
  final String? can;

  /// TD1 MRZ lines used for BAC when [accessKeyType] is [CieAccessKeyType.mrz].
  final List<String>? mrzLines;

  /// Raw TD1 MRZ text joined with newlines.
  final String? rawMrz;

  /// DG1 document code, for example `I`.
  String? documentCode;

  /// DG1 issuing state, for example `ITA`.
  String? issuingState;

  /// DG1 document number.
  String? documentNumber;

  /// DG1 date of birth in `YYMMDD` format.
  String? dateOfBirth;

  /// DG1 expiry date in `YYMMDD` format.
  String? dateOfExpiry;

  /// DG1 gender marker, usually `M` or `F`.
  String? gender;

  /// DG1 nationality code.
  String? nationality;

  /// Surname parsed from the DG1 MRZ line.
  String? lastName;

  /// Given names parsed from the DG1 MRZ line.
  String? firstName;

  /// DG11 raw full name value from tag `5F0E`.
  String? fullName;

  /// Surname extracted from [fullName].
  String? fullLastName;

  /// Given names extracted from [fullName].
  String? fullFirstName;

  /// DG11 date of birth from tag `5F2B`, usually in `CCYYMMDD` format.
  String? fullDateOfBirth;

  /// DG11 place of birth from tag `5F11`.
  String? placeOfBirth;

  /// DG11 address from tag `5F42`.
  String? address;

  /// DG11 tax code from tag `5F10`.
  String? taxCode;

  /// Error captured while reading or parsing DG11.
  String? dg11Error;

  CieSession({required this.can})
    : accessKeyType = CieAccessKeyType.can,
      mrzLines = null,
      rawMrz = null;

  CieSession.fromMrz({required List<String> mrzLines})
    : accessKeyType = CieAccessKeyType.mrz,
      can = null,
      mrzLines = List.unmodifiable(mrzLines),
      rawMrz = mrzLines.join('\n');

  /// Password material passed to PACE when that protocol is used.
  String get pacePassword {
    switch (accessKeyType) {
      case CieAccessKeyType.can:
        final value = can?.trim();
        if (value == null || value.isEmpty) {
          throw StateError('CAN mancante per PACE');
        }
        return value;
      case CieAccessKeyType.mrz:
        return mrzKeySeedText;
    }
  }

  /// MRZ information string used by BAC key derivation.
  String get mrzKeySeedText {
    final lines = mrzLines;
    if (lines == null ||
        lines.length < 3 ||
        lines[0].length < 30 ||
        lines[1].length < 30) {
      throw StateError('MRZ TD1 incompleta per derivare la chiave BAC');
    }

    final line1 = lines[0];
    final line2 = lines[1];
    return line1.substring(5, 15) +
        line2.substring(0, 7) +
        line2.substring(8, 15);
  }
}
