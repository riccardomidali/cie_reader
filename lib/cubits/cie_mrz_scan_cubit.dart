import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/mrz_scan_parser_service.dart';
import 'cie_mrz_scan_state.dart';

class CieMrzScanCubit extends Cubit<CieMrzScanState> {
  final MrzScanParserService _mrzParser;

  CieMrzScanCubit({MrzScanParserService? mrzParser})
    : _mrzParser = mrzParser ?? MrzScanParserService(),
      super(const CieMrzScanState.initial());

  void handleDetectedText(String text) {
    if (state.processed || isClosed) return;

    try {
      final scanModel = _mrzParser.tryParseCieText(text);
      if (scanModel != null) {
        emit(
          state.copyWith(
            status: 'MRZ riconosciuta, avvio lettura NFC...',
            processed: true,
            nfcScanModel: scanModel,
          ),
        );
        return;
      }
    } on MrzScanParserException catch (error) {
      emit(state.copyWith(status: error.message));
      return;
    }

    if (text.trim().isEmpty) return;

    final status = _mrzParser.hasLikelyTd1Text(text)
        ? 'MRZ rilevata, controllo dati...'
        : 'Inquadra le tre righe MRZ sul retro della CIE';
    if (state.status != status) {
      emit(state.copyWith(status: status));
    }
  }
}
