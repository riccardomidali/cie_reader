import 'package:flutter/material.dart';
import '../models/cie_session.dart';
import '../widgets/document_data_widgets.dart';

class ResultScreen extends StatelessWidget {
  final CieSession session;
  const ResultScreen({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dati CIE'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            Navigator.of(context).popUntil((route) => route.isFirst);
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DocumentDataCard(
            title: 'DG1',
            fields: [
              _f('Tipo documento', session.documentCode),
              _f('Stato emittente', session.issuingState),
              _f('Numero documento', session.documentNumber),
              _f('Nome', session.firstName),
              _f('Cognome', session.lastName),
              _f('Data di nascita', _fmtMrzDate(session.dateOfBirth)),
              _f('Sesso', session.gender),
              _f('Nazionalità', session.nationality),
              _f('Scadenza', _fmtMrzDate(session.dateOfExpiry)),
            ],
          ),
          const SizedBox(height: 12),

          DocumentDataCard(
            title: 'DG2',
            fields: [
              _f('Formato immagine', session.photoFormat),
              _f(
                'Dimensione',
                session.photoByteLength != null
                    ? '${session.photoByteLength} byte'
                    : null,
              ),
              _f('Anteprima', _dg2PreviewStatus(session)),
              _f('Errore lettura', session.dg2Error),
            ],
          ),
          if (session.photoBase64 != null) ...[
            const SizedBox(height: 12),
            DocumentPhotoCard(
              photoBase64: session.photoBase64!,
              photoFormat: session.photoFormat,
            ),
          ],
          const SizedBox(height: 12),

          DocumentDataCard(
            title: 'DG11',
            fields: [
              _f('Nome completo raw', session.fullName),
              _f('Nome', session.fullFirstName),
              _f('Cognome', session.fullLastName),
              _f('Codice fiscale', session.taxCode),
              _f('Data di nascita', _fmtFullDate(session.fullDateOfBirth)),
              _f('Luogo di nascita', session.placeOfBirth),
              _f('Indirizzo', session.address),
            ],
          ),
          const SizedBox(height: 12),

          DocumentDataCard(
            title: 'Debug',
            fields: [
              _f('Protocollo accesso', _accessProtocolLabel(session)),
              _f('Credenziale accesso', _accessCredentialLabel(session)),
              _f('CAN', session.can),
              _f('MRZ', session.rawMrz),
              ...session.recoveredDataGroups.map(
                (g) => _f(
                  g.name,
                  'FID ${g.fid.toRadixString(16).toUpperCase().padLeft(4, '0')} · ${g.length} B',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  DataField _f(String label, String? value) => DataField(label, value ?? '—');

  String _accessProtocolLabel(CieSession session) {
    switch (session.accessKeyType) {
      case CieAccessKeyType.can:
        return 'PACE';
      case CieAccessKeyType.mrz:
        return 'BAC';
    }
  }

  String _accessCredentialLabel(CieSession session) {
    switch (session.accessKeyType) {
      case CieAccessKeyType.can:
        return 'CAN';
      case CieAccessKeyType.mrz:
        return 'MRZ';
    }
  }

  String _dg2PreviewStatus(CieSession session) {
    if (session.photoBase64 == null) return 'Nessuna immagine estratta';
    if (session.photoFormat == 'JPEG') return 'Visualizzabile';
    if (session.photoFormat == 'JPEG2000') {
      return 'Recuperata ma non renderizzabile nativamente';
    }
    return 'Formato non riconosciuto';
  }

  /// YYYYMMDD (da DG11) → gg/mm/aaaa
  String? _fmtFullDate(String? s) {
    if (s == null || s.length < 8) return null;
    return '${s.substring(6, 8)}/${s.substring(4, 6)}/${s.substring(0, 4)}';
  }

  /// YYMMDD (da MRZ) → gg/mm/yy
  String? _fmtMrzDate(String? s) {
    if (s == null || s.length != 6) return null;
    return '${s.substring(4, 6)}/${s.substring(2, 4)}/${s.substring(0, 2)}';
  }
}
