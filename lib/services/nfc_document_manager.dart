import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';

import '../models/cie_scan_model.dart';
import '../models/document_data_model.dart';
import '../models/document_reader_result_model.dart';
import '../models/document_scan_model.dart';
import '../models/passport_scan_model.dart';
import 'mrtd/bac_auth_service.dart';
import 'mrtd/dg_parsers.dart';
import 'mrtd/flutter_nfc_kit_apdu.dart';
import 'mrtd/mrtd_apdu.dart';
import 'mrtd/mrtd_file_reader.dart';
import 'mrtd/secure_messaging.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint('[NFC ${DateTime.now().toIso8601String()}] $message');
  }
}

void _debugError(String message, Object error, StackTrace stackTrace) {
  if (kDebugMode) {
    _debugLog('$message: $error');
    debugPrintStack(
      label: '[NFC] stack trace',
      stackTrace: stackTrace,
      maxFrames: 12,
    );
  }
}

Future<T> _traceStep<T>(String name, Future<T> Function() action) async {
  final stopwatch = Stopwatch()..start();
  _debugLog('$name start');
  try {
    final result = await action();
    _debugLog('$name done in ${stopwatch.elapsedMilliseconds}ms');
    return result;
  } catch (error, stackTrace) {
    _debugError(
      '$name failed after ${stopwatch.elapsedMilliseconds}ms',
      error,
      stackTrace,
    );
    rethrow;
  }
}

class NfcDocumentReadException implements Exception {
  final String message;

  const NfcDocumentReadException(this.message);

  @override
  String toString() => message;
}

/// Manages NFC reading for supported document scan models.
///
/// This class owns the platform NFC session lifecycle and orchestrates the
/// document-specific workflows. Low-level concerns such as APDU transport,
/// BAC, secure messaging, MRTD file reading, and Data Group parsing live in
/// smaller services under `lib/services/mrtd`.
class NfcDocumentManager {
  static const _androidReaderModeFlags = 0x1 | 0x2 | 0x80;
  static const _nfcPollTimeout = Duration(seconds: 30);
  static const _nfcTransceiveTimeout = Duration(seconds: 10);
  static const _presenceCheckDelay = Duration(milliseconds: 2500);

  final BacAuthService _bacAuthService;
  final MrtdFileReader _fileReader;

  NfcDocumentManager({
    BacAuthService? bacAuthService,
    MrtdFileReader? fileReader,
  }) : _bacAuthService = bacAuthService ?? BacAuthService(),
       _fileReader = fileReader ?? MrtdFileReader();

  Future<void> stopSession() async {
    await _finishNfcSession();
  }

  Future<DocumentReaderResultModel> readDocument({
    required DocumentScanModel<DocumentDataModel> scanModel,
    required void Function(String message) onStatus,
  }) {
    return switch (scanModel) {
      CieScanModel() => _readCie(scanModel: scanModel, onStatus: onStatus),
      PassportScanModel() => _readPassport(
        scanModel: scanModel,
        onStatus: onStatus,
      ),
      _ => throw NfcDocumentReadException('Documento NFC non supportato'),
    };
  }

  /// Starts a CIE NFC read and reads DG1 and DG11 when available.
  Future<CieDocumentReaderResultModel> _readCie({
    required CieScanModel scanModel,
    required void Function(String message) onStatus,
  }) async {
    final totalStopwatch = Stopwatch()..start();
    _debugLog(
      'CIE read start: mrzKeyLength=${scanModel.mrzKeySeedText.length}',
    );

    if (!await _isNfcAvailable()) {
      _debugLog('CIE read abort: NFC not available');
      throw const NfcDocumentReadException(
        'NFC non disponibile su questo dispositivo',
      );
    }

    try {
      onStatus('Avvicina la CIE al telefono...');
      final apduTag = await _pollFlutterNfcKitTag(
        iosAlertMessage: 'Avvicina la CIE al telefono',
      );
      onStatus('Carta rilevata, selezione AID MRTD...');

      await _traceStep(
        'CIE SELECT MRTD AID before BAC',
        () => _fileReader.selectMrtdApplication(apduTag: apduTag),
      );
      onStatus('Avvio BAC con dati MRZ...');
      final secureMessaging = await _traceStep(
        'CIE BAC',
        () => _bacAuthService.performBacWithMrzInformation(
          apduTag: apduTag,
          mrzInformation: scanModel.mrzKeySeedText,
        ),
      );
      onStatus('BAC completato, lettura DG1...');

      final dg1 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0101,
        secureMessaging: secureMessaging,
      );
      CieDg1Parser.parse(dg1, scanModel);

      onStatus('DG1 letto, lettura dati aggiuntivi...');
      await _readOptionalCieDg11(apduTag, secureMessaging, scanModel);

      await _finishNfcSession(iosAlertMessage: 'Lettura completata');
      _debugLog('CIE read success in ${totalStopwatch.elapsedMilliseconds}ms');
      return scanModel.toResult();
    } on PlatformException catch (error, stackTrace) {
      final mappedError = _mapPlatformException(error);
      _debugPlatformException(
        'CIE read platform exception',
        error,
        mappedError,
        stackTrace,
      );
      await _finishNfcSession(iosErrorMessage: mappedError);
      throw NfcDocumentReadException(mappedError);
    } catch (error, stackTrace) {
      if (error is NfcDocumentReadException) {
        rethrow;
      }
      final message = error.toString();
      _debugError('CIE read failed', error, stackTrace);
      await _finishNfcSession(iosErrorMessage: message);
      throw NfcDocumentReadException(message);
    }
  }

  /// Starts a passport NFC read and reads DG1.
  ///
  /// The input [scanModel] must contain valid TD3 MRZ lines because BAC derives
  /// its access keys from MRZ data.
  Future<PassportDocumentReaderResultModel> _readPassport({
    required PassportScanModel scanModel,
    required void Function(String message) onStatus,
  }) async {
    final totalStopwatch = Stopwatch()..start();
    _debugLog(
      'Passport read start: bacKeyLength=${scanModel.bacKeySeedText.length}',
    );

    if (!await _isNfcAvailable()) {
      _debugLog('Passport read abort: NFC not available');
      throw const NfcDocumentReadException(
        'NFC non disponibile su questo dispositivo',
      );
    }

    try {
      onStatus('Avvicina il passaporto al telefono...');
      final apduTag = await _pollFlutterNfcKitTag(
        iosAlertMessage: 'Avvicina il passaporto al telefono',
      );
      onStatus('Passaporto rilevato, selezione AID MRTD...');

      await _traceStep(
        'Passport SELECT MRTD AID before BAC',
        () => _fileReader.selectMrtdApplication(apduTag: apduTag),
      );
      onStatus('Avvio BAC con dati MRZ...');
      final secureMessaging = await _traceStep(
        'Passport BAC',
        () =>
            _bacAuthService.performBac(apduTag: apduTag, scanModel: scanModel),
      );

      onStatus('BAC completato, lettura DG1...');
      final dg1 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0101,
        secureMessaging: secureMessaging,
      );
      PassportDg1Parser.parse(dg1, scanModel);

      onStatus('DG1 letto, completamento...');

      await _finishNfcSession(iosAlertMessage: 'Lettura completata');
      _debugLog(
        'Passport read success in ${totalStopwatch.elapsedMilliseconds}ms',
      );
      return scanModel.toResult();
    } on PlatformException catch (error, stackTrace) {
      final mappedError = _mapPlatformException(error);
      _debugPlatformException(
        'Passport read platform exception',
        error,
        mappedError,
        stackTrace,
      );
      await _finishNfcSession(iosErrorMessage: mappedError);
      throw NfcDocumentReadException(mappedError);
    } catch (error, stackTrace) {
      if (error is NfcDocumentReadException) {
        rethrow;
      }
      final message = error.toString();
      _debugError('Passport read failed', error, stackTrace);
      await _finishNfcSession(iosErrorMessage: message);
      throw NfcDocumentReadException(message);
    }
  }

  Future<bool> _isNfcAvailable() async {
    final availability = await _traceStep(
      'NFC availability check',
      () => FlutterNfcKit.nfcAvailability,
    );
    _debugLog('NFC availability=${availability.name}');
    return availability == NFCAvailability.available;
  }

  Future<ApduTag> _pollFlutterNfcKitTag({
    required String iosAlertMessage,
  }) async {
    _debugLog(
      'NFC poll config: timeout=${_nfcPollTimeout.inSeconds}s, '
      'transceiveTimeout=${_nfcTransceiveTimeout.inSeconds}s, '
      'presenceDelay=${_presenceCheckDelay.inMilliseconds}ms, '
      'androidReaderModeFlags=0x${_androidReaderModeFlags.toRadixString(16)}',
    );
    final tag = await _traceStep(
      'NFC poll',
      () => FlutterNfcKit.poll(
        timeout: _nfcPollTimeout,
        androidPlatformSound: false,
        androidCheckNDEF: false,
        androidReaderModeFlags: _androidReaderModeFlags,
        iosAlertMessage: iosAlertMessage,
        readIso14443A: true,
        readIso14443B: true,
        readIso18092: false,
        readIso15693: false,
        extraReaderPresenceCheckDelay: _presenceCheckDelay,
      ),
    );
    _debugLog(
      'Flutter NFC Kit tag: type=${tag.type.name} standard=${tag.standard}',
    );
    _debugTagDetails(tag);
    if (tag.type == NFCTagType.unknown) {
      throw Exception('Tag NFC non compatibile');
    }
    return const FlutterNfcKitApduTag(timeout: _nfcTransceiveTimeout);
  }

  void _debugTagDetails(NFCTag tag) {
    _debugLog(
      'Tag full detail: type=${tag.type.name}, standard=${tag.standard}, '
      'id=${tag.id}, '
      'atqa=${tag.atqa}, sak=${tag.sak}, '
      'historicalBytes=${tag.historicalBytes}, '
      'protocolInfo=${tag.protocolInfo}, '
      'applicationData=${tag.applicationData}, '
      'hiLayerResponse=${tag.hiLayerResponse}, '
      'ndefAvailable=${tag.ndefAvailable}, ndefType=${tag.ndefType}, '
      'ndefCapacity=${tag.ndefCapacity}, '
      'ndefWritable=${tag.ndefWritable}, '
      'ndefCanMakeReadOnly=${tag.ndefCanMakeReadOnly}, '
      'mifare=${tag.mifareInfo?.toJson()}',
    );
  }

  Future<void> _finishNfcSession({
    String? iosAlertMessage,
    String? iosErrorMessage,
  }) async {
    try {
      _debugLog(
        'NFC finish session start: hasAlert=${iosAlertMessage != null}, '
        'hasError=${iosErrorMessage != null}',
      );
      await FlutterNfcKit.finish(
        iosAlertMessage: iosAlertMessage,
        iosErrorMessage: iosErrorMessage,
      );
      _debugLog('NFC finish session done');
    } catch (error, stackTrace) {
      _debugError('NFC finish session ignored failure', error, stackTrace);
      // The session may already be closed after a timeout or tag loss.
    }
  }

  Future<void> _readOptionalCieDg11(
    ApduTag apduTag,
    SmSession secureMessaging,
    CieScanModel scanModel,
  ) async {
    try {
      final dg11 = await _traceStep(
        'CIE DG11 read',
        () => _fileReader.readDataGroup(
          apduTag: apduTag,
          fid: 0x010B,
          secureMessaging: secureMessaging,
        ),
      );
      CieDg11Parser.parse(dg11, scanModel);
      _debugLog('CIE DG11 parsed: bytes=${dg11.length}');
    } catch (error) {
      _debugLog('DG11 skip: $error');
    }
  }

  String _mapPlatformException(PlatformException error) {
    final code = error.code.toLowerCase();
    final message = (error.message ?? '').toLowerCase();
    final details = error.details?.toString().toLowerCase() ?? '';

    if (code == '408' || message.contains('timeout')) {
      return 'Nessun documento NFC rilevato. Tieni il documento fermo sul retro del telefono e riprova.';
    }

    if (code == '409' || message.contains('canceled')) {
      return 'Lettura NFC annullata.';
    }

    if (code == '404' || message.contains('nfc not available')) {
      return 'NFC non disponibile su questo dispositivo';
    }

    if (code == '503' ||
        message.contains('tag already removed') ||
        details.contains('tag already removed') ||
        details.contains('tag was lost')) {
      return 'Connessione NFC persa. Tieni il documento fermo sul retro del telefono e riprova.';
    }

    if (code == 'io_exception' && message.contains('tag was lost')) {
      return 'Connessione NFC persa. Tieni il documento fermo sul retro del telefono e riprova.';
    }

    if (code == 'io_exception' ||
        code == '500' ||
        message.contains('communication error')) {
      return 'Errore di comunicazione NFC. Tieni il documento aderente al telefono e riprova.';
    }

    return error.message ?? error.toString();
  }

  void _debugPlatformException(
    String context,
    PlatformException error,
    String mappedError,
    StackTrace stackTrace,
  ) {
    if (!kDebugMode) {
      return;
    }
    _debugLog(
      '$context: code=${error.code}, message=${error.message}, '
      'details=${error.details}, mapped="$mappedError"',
    );
    debugPrintStack(
      label: '[NFC] platform stack trace',
      stackTrace: stackTrace,
      maxFrames: 12,
    );
  }
}
