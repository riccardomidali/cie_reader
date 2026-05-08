import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/cie_session.dart';
import '../services/jpeg2000_service.dart';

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
          _DataCard(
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

          _DataCard(
            title: 'DG2',
            fields: [
              _f('Formato immagine', session.photoFormat),
              _f('Dimensione', session.photoByteLength != null ? '${session.photoByteLength} byte' : null),
              _f('Anteprima', _dg2PreviewStatus(session)),
              _f('Errore lettura', session.dg2Error),
            ],
          ),
          if (session.photoBase64 != null) ...[
            const SizedBox(height: 12),
            _PhotoCard(photoBase64: session.photoBase64!, photoFormat: session.photoFormat),
          ],
          const SizedBox(height: 12),

          _DataCard(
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

          _DataCard(
            title: 'Debug',
            fields: [
              _f('CAN', session.can),
              ...session.recoveredDataGroups.map(
                (g) => _f(g.name, 'FID ${g.fid.toRadixString(16).toUpperCase().padLeft(4, '0')} · ${g.length} B'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  _Field _f(String label, String? value) => _Field(label, value ?? '—');

  String _dg2PreviewStatus(CieSession session) {
    if (session.photoBase64 == null) return 'Nessuna immagine estratta';
    if (session.photoFormat == 'JPEG') return 'Visualizzabile';
    if (session.photoFormat == 'JPEG2000') return 'Recuperata ma non renderizzabile nativamente';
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

// ─── Widget helper ────────────────────────────────────────────────────────────

class _Field {
  final String label;
  final String value;
  const _Field(this.label, this.value);
}

class _DataCard extends StatelessWidget {
  final String title;
  final List<_Field> fields;
  const _DataCard({required this.title, required this.fields});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.blue.shade800),
            ),
            const Divider(height: 16),
            ...fields.map(
              (f) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 148,
                      child: Text(f.label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                    Expanded(
                      child: Text(f.value, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCard extends StatelessWidget {
  final String photoBase64;
  final String? photoFormat;

  const _PhotoCard({required this.photoBase64, required this.photoFormat});

  @override
  Widget build(BuildContext context) {
    final Uint8List originalBytes;
    try {
      originalBytes = base64Decode(photoBase64);
    } catch (_) {
      return const SizedBox.shrink();
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Foto (DG2)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.blue.shade800),
            ),
            const Divider(height: 16),
            if (photoFormat == 'JPEG2000')
              FutureBuilder<Uint8List>(
                future: Jpeg2000Service.decodeToPng(originalBytes),
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError || !snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Immagine DG2 recuperata ma non decodificabile su questo dispositivo.'),
                    );
                  }
                  return _DecodedPhoto(bytes: snapshot.data!);
                },
              )
            else
              _DecodedPhoto(bytes: originalBytes),
          ],
        ),
      ),
    );
  }
}

class _DecodedPhoto extends StatelessWidget {
  final Uint8List bytes;

  const _DecodedPhoto({required this.bytes});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(
        bytes,
        height: 220,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Immagine DG2 recuperata ma non visualizzabile su questo dispositivo.'),
          );
        },
      ),
    );
  }
}
