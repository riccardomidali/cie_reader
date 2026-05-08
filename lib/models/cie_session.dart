class RecoveredDataGroup {
  final String name;
  final int fid;
  final int length;

  const RecoveredDataGroup({required this.name, required this.fid, required this.length});
}

class CieSession {
  // ── Input ──────────────────────────────────────────────────────────────────
  final String can;

  // ── DG1 — MRZ (dati abbreviati) ───────────────────────────────────────────
  String? documentCode; // es. I<
  String? issuingState; // es. ITA
  String? documentNumber; // es. ZZ00000ZZ
  String? dateOfBirth; // YYMMDD
  String? dateOfExpiry; // YYMMDD
  String? gender; // M / F
  String? nationality; // ITA
  String? lastName; // da riga 3 MRZ (abbreviato)
  String? firstName; // da riga 3 MRZ (abbreviato)

  // ── DG2 — Foto ────────────────────────────────────────────────────────────
  /// Bytes grezzi dell'immagine (JPEG o JPEG2000) pronti per Image.memory()
  String? photoBase64;
  String? photoFormat; // JPEG / JPEG2000
  int? photoByteLength;
  String? dg2Error;

  // ── DG11 — Dati personali completi ────────────────────────────────────────
  String? fullName; // tag 5F0E: COGNOME<<NOME
  String? fullLastName; // estratto da fullName
  String? fullFirstName; // estratto da fullName
  String? fullDateOfBirth; // tag 5F2B: CCYYMMDD
  String? placeOfBirth; // tag 5F11: Comune (Provincia)
  String? address; // tag 5F42: Via<Comune<Provincia
  String? taxCode; // tag 5F10: codice fiscale
  String? dg11Error;

  // ── Debug ─────────────────────────────────────────────────────────────────
  final List<RecoveredDataGroup> recoveredDataGroups = [];

  CieSession({required this.can});

  void addRecoveredDataGroup({required String name, required int fid, required int length}) {
    recoveredDataGroups.add(RecoveredDataGroup(name: name, fid: fid, length: length));
  }
}
