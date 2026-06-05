import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/jpeg2000_service.dart';

class DataField {
  final String label;
  final String value;

  const DataField(this.label, this.value);
}

class DocumentDataCard extends StatelessWidget {
  final String title;
  final List<DataField> fields;

  const DocumentDataCard({
    super.key,
    required this.title,
    required this.fields,
  });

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
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade800,
              ),
            ),
            const Divider(height: 16),
            ...fields.map(
              (field) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 148,
                      child: Text(
                        field.label,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        field.value,
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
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

class DocumentPhotoCard extends StatelessWidget {
  final String photoBase64;
  final String? photoFormat;

  const DocumentPhotoCard({
    super.key,
    required this.photoBase64,
    required this.photoFormat,
  });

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
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade800,
              ),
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
                      child: Text(
                        'Immagine DG2 recuperata ma non decodificabile su questo dispositivo.',
                      ),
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
            child: Text(
              'Immagine DG2 recuperata ma non visualizzabile su questo dispositivo.',
            ),
          );
        },
      ),
    );
  }
}
