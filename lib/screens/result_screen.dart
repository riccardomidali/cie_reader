import 'package:flutter/material.dart';

import '../models/document_reader_result_model.dart';
import '../navigation/document_reader_router.dart';
import '../widgets/document_data_widgets.dart';

class ResultScreen extends StatelessWidget {
  final CieDocumentReaderResultModel result;

  const ResultScreen({super.key, required this.result});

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
            DocumentReaderNavigation.openSelection(context);
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DocumentDataCard(
            title: 'Dati documento',
            fields: [
              _f('Nome', result.firstName),
              _f('Cognome', result.lastName),
              _f('Data di nascita', _formatDate(result.dateOfBirth)),
              _f('Codice fiscale', result.taxCode),
            ],
          ),
        ],
      ),
    );
  }

  DataField _f(String label, String? value) => DataField(label, value ?? '-');

  String? _formatDate(DateTime? date) {
    if (date == null) return null;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year.toString().padLeft(4, '0')}';
  }
}
