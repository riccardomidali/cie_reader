import 'package:flutter/material.dart';

import '../navigation/document_reader_router.dart';

class DocumentSelectionPage extends StatelessWidget {
  const DocumentSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Seleziona documento'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Quale documento vuoi scansionare?',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            _DocumentChoiceCard(
              icon: Icons.credit_card_outlined,
              title: 'Scansiona CIE',
              subtitle:
                  'Scanner MRZ enhanced sul retro e lettura chip NFC della CIE.',
              onTap: () {
                DocumentReaderNavigation.openCieMrzScan(context);
              },
            ),
            const SizedBox(height: 12),
            _DocumentChoiceCard(
              icon: Icons.travel_explore_outlined,
              title: 'Scansiona Passaporto Enhanced',
              subtitle:
                  'Scanner MRZ enhanced, validazione e lettura NFC del passaporto.',
              onTap: () {
                DocumentReaderNavigation.openPassportMrzScan(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DocumentChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.blue.shade800),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
