import 'package:flutter/material.dart';

import '../models/passport_session.dart';
import '../widgets/document_data_widgets.dart';

class PassportResultScreen extends StatelessWidget {
  final PassportSession session;

  const PassportResultScreen({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dati Passaporto'),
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
            title: 'MRZ',
            fields: [
              _f('Origine', 'OCR'),
              _f('Tipo documento', session.documentType),
              _f('Paese emittente', session.issuingState),
              _f('Numero documento', session.documentNumber),
              _f('Nome', session.firstName),
              _f('Cognome', session.lastName),
              _f('Data di nascita', _formatDate(session.dateOfBirth)),
              _f('Sesso', session.gender),
              _f('Nazionalita', session.nationality),
              _f('Scadenza', _formatDate(session.dateOfExpiry)),
              _f('Codice personale', session.personalNumber),
              _f('Codice opzionale', session.optionalData),
            ],
          ),
          const SizedBox(height: 12),
          DocumentDataCard(
            title: 'DG1',
            fields: [
              _f('Stato', _dataGroupStatus(0x0101, session.dg1Error)),
              _f('Origine', _hasDataGroup(0x0101) ? 'Chip NFC' : '-'),
              _f('Tipo documento', session.documentType),
              _f('Paese emittente', session.issuingState),
              _f('Numero documento', session.documentNumber),
              _f('Nome', session.firstName),
              _f('Cognome', session.lastName),
              _f('Data di nascita', _formatDate(session.dateOfBirth)),
              _f('Sesso', session.gender),
              _f('Nazionalita', session.nationality),
              _f('Scadenza', _formatDate(session.dateOfExpiry)),
              _f('Codice personale', session.personalNumber),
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
            title: 'NFC',
            fields: [
              _f('Tentativo NFC', session.nfcAttempted ? 'Si' : 'No'),
              _f(
                'Lettura NFC',
                session.nfcCompleted ? 'Completata' : 'Non completata',
              ),
              _f('Errore NFC', session.nfcError),
              _f('Errore DG1', session.dg1Error),
              _f('Errore DG11', session.dg11Error),
              ...session.recoveredDataGroups.map(
                (group) => _f(
                  group.name,
                  'FID ${group.fid.toRadixString(16).toUpperCase().padLeft(4, '0')} - ${group.length} B',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DocumentDataCard(
            title: 'DG11',
            fields: [
              _f('Stato', _dataGroupStatus(0x010B, session.dg11Error)),
              _f('Nome completo raw', session.fullName),
              _f('Nome', session.fullFirstName),
              _f('Cognome', session.fullLastName),
              _f('Data di nascita', _formatFullDate(session.fullDateOfBirth)),
              _f('Luogo di nascita', session.placeOfBirth),
              _f('Indirizzo', session.address),
              _f('Nota', session.dg11Error),
            ],
          ),
        ],
      ),
    );
  }

  DataField _f(String label, String? value) => DataField(label, value ?? '-');

  bool _hasDataGroup(int fid) {
    return session.recoveredDataGroups.any((group) => group.fid == fid);
  }

  String _dataGroupStatus(int fid, String? error) {
    if (_hasDataGroup(fid)) {
      return 'Letto dal chip';
    }
    return error ?? 'Non letto';
  }

  String? _formatDate(DateTime? date) {
    if (date == null) return null;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year.toString().padLeft(4, '0')}';
  }

  String? _formatFullDate(String? value) {
    if (value == null || value.length < 8) return null;
    return '${value.substring(6, 8)}/${value.substring(4, 6)}/${value.substring(0, 4)}';
  }

  String _dg2PreviewStatus(PassportSession session) {
    if (session.photoBase64 == null) return 'Nessuna immagine estratta';
    if (session.photoFormat == 'JPEG') return 'Visualizzabile';
    if (session.photoFormat == 'JPEG2000') {
      return 'Recuperata ma non renderizzabile nativamente';
    }
    return 'Formato non riconosciuto';
  }
}
