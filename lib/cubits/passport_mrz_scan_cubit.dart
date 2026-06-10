import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/mrz_scan_parser_service.dart';
import 'passport_mrz_scan_state.dart';

class PassportMrzScanCubit extends Cubit<PassportMrzScanState> {
  final MrzScanParserService _mrzParser;

  PassportMrzScanCubit({MrzScanParserService? mrzParser})
    : _mrzParser = mrzParser ?? MrzScanParserService(),
      super(const PassportMrzScanState.initial());

  void handleDetectedText(String text) {
    if (state.processed || isClosed) return;

    final scanModel = _mrzParser.tryParsePassportText(text);
    if (scanModel != null) {
      emit(
        state.copyWith(
          processed: true,
          nfcScanModel: scanModel,
          status: 'MRZ riconosciuta, avvio lettura NFC...',
        ),
      );
      return;
    }

    if (text.trim().isEmpty) return;

    final status = _mrzParser.hasLikelyTd3Text(text)
        ? 'MRZ rilevata, controllo dati...'
        : 'Inquadra le due righe MRZ in basso al passaporto';
    if (state.status != status) {
      emit(state.copyWith(status: status));
    }
  }
}
