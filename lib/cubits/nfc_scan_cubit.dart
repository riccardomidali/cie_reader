import 'package:flutter_bloc/flutter_bloc.dart';

import '../models/document_data_model.dart';
import '../models/document_scan_model.dart';
import '../services/nfc_document_manager.dart';
import 'nfc_scan_state.dart';

class NfcScanCubit extends Cubit<NfcScanState> {
  final DocumentScanModel<DocumentDataModel> _scanModel;
  final NfcDocumentManager _nfcDocumentManager;

  NfcScanCubit({
    required DocumentScanModel<DocumentDataModel> scanModel,
    NfcDocumentManager? nfcDocumentManager,
  }) : _scanModel = scanModel,
       _nfcDocumentManager = nfcDocumentManager ?? NfcDocumentManager(),
       super(NfcScanState.initial(scanModel));

  Future<void> start() async {
    if (state.loading) return;

    _safeEmit(
      NfcScanState.initial(
        _scanModel,
      ).copyWith(loading: true, clearResult: true),
    );

    try {
      final result = await _nfcDocumentManager.readDocument(
        scanModel: _scanModel,
        onStatus: _handleStatus,
      );
      _safeEmit(
        state.copyWith(
          status: 'Lettura completata',
          loading: false,
          documentDetected: true,
          currentStep: 4,
          result: result,
        ),
      );
    } on NfcDocumentReadException catch (error) {
      _safeEmit(
        state.copyWith(status: 'Errore: ${error.message}', loading: false),
      );
    } catch (error) {
      _safeEmit(state.copyWith(status: 'Errore: $error', loading: false));
    }
  }

  void _handleStatus(String message) {
    _safeEmit(
      state.copyWith(
        status: message,
        documentDetected: state.documentDetected || _isReadingStatus(message),
        currentStep: _stepFromStatus(message),
      ),
    );
  }

  bool _isReadingStatus(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('rilevat') ||
        normalized.contains('preparazione') ||
        normalized.contains('bac') ||
        normalized.contains('accesso') ||
        normalized.contains('dg1') ||
        normalized.contains('dati aggiuntivi');
  }

  int _stepFromStatus(String message) {
    final normalized = message.toLowerCase();
    if (normalized.contains('lettura completata')) {
      return 4;
    }
    if (normalized.contains('dati aggiuntivi')) {
      return 3;
    }
    if (normalized.contains('dg1')) {
      return 2;
    }
    if (normalized.contains('bac') ||
        normalized.contains('accesso') ||
        normalized.contains('aid')) {
      return 1;
    }
    return 0;
  }

  void _safeEmit(NfcScanState nextState) {
    if (!isClosed) emit(nextState);
  }

  @override
  Future<void> close() async {
    await _nfcDocumentManager.stopSession();
    return super.close();
  }
}
