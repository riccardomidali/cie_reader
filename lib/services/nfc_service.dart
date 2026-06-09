import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';

import '../models/cie_session.dart';
import '../models/passport_session.dart';
import 'mrtd/bac_auth_service.dart';
import 'mrtd/dg_parsers.dart';
import 'mrtd/flutter_nfc_kit_apdu.dart';
import 'mrtd/mrtd_apdu.dart';
import 'mrtd/mrtd_file_reader.dart';
import 'mrtd/secure_messaging.dart';
import 'mrtd_pace_service.dart';

export 'mrtd/dg_parsers.dart';
export 'mrtd/mrtd_apdu.dart';
export 'mrtd/secure_messaging.dart';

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

/// Reads CIE and passport chips through NFC.
///
/// Keep this class as a thin orchestration layer. New reusable NFC behaviors
/// should usually be implemented in the MRTD modules and called from here, so
/// other flows can reuse them without depending on this UI-oriented facade.
///
/// This class owns the platform NFC session lifecycle and orchestrates the
/// document-specific workflows. Low-level concerns such as APDU transport,
/// PACE/BAC, secure messaging, MRTD file reading, and Data Group parsing live in
/// smaller services under `lib/services/mrtd`.
class NfcService {
  static const _androidReaderModeFlags = 0x1 | 0x2 | 0x80;
  static const _nfcPollTimeout = Duration(seconds: 30);
  static const _nfcTransceiveTimeout = Duration(seconds: 10);
  static const _presenceCheckDelay = Duration(milliseconds: 2500);

  final MrtdPaceService _paceService;
  final BacAuthService _bacAuthService;
  final MrtdFileReader _fileReader;
  final bool readPhotoDataGroup;

  NfcService({
    MrtdPaceService? paceService,
    BacAuthService? bacAuthService,
    MrtdFileReader? fileReader,
    this.readPhotoDataGroup = false,
  }) : _paceService = paceService ?? MrtdPaceService(),
       _bacAuthService = bacAuthService ?? BacAuthService(),
       _fileReader = fileReader ?? MrtdFileReader();

  Future<void> stopSession() async {
    await _finishNfcSession();
  }

  /// Starts a CIE NFC session and reads DG1 and DG11 when available.
  ///
  /// DG2, which contains the photo, is disabled by default because it is much
  /// larger than the other data groups and can make Android NFC reads less
  /// stable. Pass [readPhotoDataGroup] to opt in.
  ///
  /// The input [session] must already contain either the CAN extracted from OCR
  /// or manual entry, or valid TD1 MRZ lines. Status and completion are
  /// callback-based to match the existing screens; a future host-app flow can
  /// wrap this in a result object.
  Future<void> readCie({
    required CieSession session,
    required void Function(String message) onStatus,
    required void Function(CieSession session) onSuccess,
    required void Function(String error) onError,
  }) async {
    final totalStopwatch = Stopwatch()..start();
    _debugLog(
      'CIE read start: accessKeyType=${session.accessKeyType.name}, '
      'readPhotoDataGroup=$readPhotoDataGroup',
    );

    if (!await _isNfcAvailable()) {
      _debugLog('CIE read abort: NFC not available');
      onError('NFC non disponibile su questo dispositivo');
      return;
    }

    try {
      onStatus('Avvicina la CIE al telefono...');
      final apduTag = await _pollFlutterNfcKitTag(
        iosAlertMessage: 'Avvicina la CIE al telefono',
      );
      onStatus('Carta rilevata, preparazione accesso...');

      final secureMessaging = await _establishCieSecureMessaging(
        apduTag: apduTag,
        session: session,
        onStatus: onStatus,
      );
      onStatus('Accesso completato, lettura DG1...');

      final dg1 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0101,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG1',
        fid: 0x0101,
        length: dg1.length,
      );
      CieDg1Parser.parse(dg1, session);

      if (readPhotoDataGroup) {
        onStatus('DG1 letto, lettura foto...');
        await _readOptionalCieDg2(apduTag, secureMessaging, session);
        onStatus('Foto letta, lettura dati aggiuntivi...');
      } else {
        _skipCieDg2(session);
        onStatus('DG1 letto, lettura dati aggiuntivi...');
      }

      await _readOptionalCieDg11(apduTag, secureMessaging, session);

      await _finishNfcSession(iosAlertMessage: 'Lettura completata');
      _debugLog('CIE read success in ${totalStopwatch.elapsedMilliseconds}ms');
      onSuccess(session);
    } on PlatformException catch (error, stackTrace) {
      final mappedError = _mapPlatformException(error);
      _debugPlatformException(
        'CIE read platform exception',
        error,
        mappedError,
        stackTrace,
      );
      await _finishNfcSession(iosErrorMessage: mappedError);
      onError(mappedError);
    } catch (error, stackTrace) {
      final message = error.toString();
      _debugError('CIE read failed', error, stackTrace);
      await _finishNfcSession(iosErrorMessage: message);
      onError(message);
    }
  }

  Future<SmSession> _establishCieSecureMessaging({
    required ApduTag apduTag,
    required CieSession session,
    required void Function(String message) onStatus,
  }) async {
    switch (session.accessKeyType) {
      case CieAccessKeyType.can:
        _debugLog(
          'CIE access: PACE with CAN present=${session.can?.isNotEmpty == true}',
        );
        onStatus('Avvio PACE con CAN...');
        final secureMessaging = await _traceStep(
          'CIE PACE',
          () => _performPace(apduTag, session),
        );
        onStatus('PACE completato, selezione AID MRTD...');
        await _traceStep(
          'CIE SELECT MRTD AID after PACE',
          () => _fileReader.selectMrtdApplication(
            apduTag: apduTag,
            secureMessaging: secureMessaging,
          ),
        );
        return secureMessaging;
      case CieAccessKeyType.mrz:
        _debugLog(
          'CIE access: BAC with MRZ present=${session.rawMrz?.isNotEmpty == true}, '
          'mrzKeyLength=${session.mrzKeySeedText.length}',
        );
        onStatus('Selezione AID MRTD...');
        await _traceStep(
          'CIE SELECT MRTD AID before BAC',
          () => _fileReader.selectMrtdApplication(apduTag: apduTag),
        );
        onStatus('Avvio BAC con dati MRZ...');
        return _traceStep(
          'CIE BAC',
          () => _bacAuthService.performBacWithMrzInformation(
            apduTag: apduTag,
            mrzInformation: session.mrzKeySeedText,
          ),
        );
    }
  }

  /// Starts a passport NFC session and reads DG1 and DG11 when available.
  ///
  /// DG2, which contains the photo, is disabled by default because it is much
  /// larger than the other data groups and can make Android NFC reads less
  /// stable. Pass [readPhotoDataGroup] to opt in.
  ///
  /// The input [session] must contain valid TD3 MRZ lines because BAC derives
  /// its access keys from MRZ data.
  Future<void> readPassport({
    required PassportSession session,
    required void Function(String message) onStatus,
    required void Function(PassportSession session) onSuccess,
    required void Function(String error) onError,
  }) async {
    final totalStopwatch = Stopwatch()..start();
    _debugLog(
      'Passport read start: readPhotoDataGroup=$readPhotoDataGroup, '
      'bacKeyLength=${session.bacKeySeedText.length}',
    );

    if (!await _isNfcAvailable()) {
      session.nfcAttempted = true;
      session.nfcError = 'NFC non disponibile su questo dispositivo';
      _debugLog('Passport read abort: NFC not available');
      onError(session.nfcError!);
      return;
    }

    session.nfcAttempted = true;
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
        () => _bacAuthService.performBac(apduTag: apduTag, session: session),
      );

      onStatus('BAC completato, lettura DG1...');
      final dg1 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0101,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG1',
        fid: 0x0101,
        length: dg1.length,
      );
      PassportDg1Parser.parse(dg1, session);

      if (readPhotoDataGroup) {
        onStatus('DG1 letto, lettura foto...');
        await _readOptionalPassportDg2(apduTag, secureMessaging, session);
        onStatus('Foto letta, lettura dati aggiuntivi...');
      } else {
        _skipPassportDg2(session);
        onStatus('DG1 letto, lettura dati aggiuntivi...');
      }
      await _readOptionalPassportDg11(apduTag, secureMessaging, session);

      session.nfcCompleted = true;
      await _finishNfcSession(iosAlertMessage: 'Lettura completata');
      _debugLog(
        'Passport read success in ${totalStopwatch.elapsedMilliseconds}ms',
      );
      onSuccess(session);
    } on PlatformException catch (error, stackTrace) {
      session.nfcError = _mapPlatformException(error);
      _debugPlatformException(
        'Passport read platform exception',
        error,
        session.nfcError!,
        stackTrace,
      );
      await _finishNfcSession(iosErrorMessage: session.nfcError);
      onError(session.nfcError!);
    } catch (error, stackTrace) {
      session.nfcError = error.toString();
      _debugError('Passport read failed', error, stackTrace);
      await _finishNfcSession(iosErrorMessage: session.nfcError);
      onError(session.nfcError!);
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

  Future<SmSession> _performPace(ApduTag apduTag, CieSession session) async {
    _debugLog(
      'CIE PACE access type=${session.accessKeyType.name}, '
      'passwordLength=${session.pacePassword.length}',
    );

    final paceResult = await _paceService.performPace(
      transceiver: MrtdApduTransceiverAdapter(apduTag),
      password: session.pacePassword,
      passwordType: switch (session.accessKeyType) {
        CieAccessKeyType.can => PacePasswordType.can,
        CieAccessKeyType.mrz => PacePasswordType.mrz,
      },
    );
    return SmSession(
      ksEnc: paceResult.ksEnc,
      ksMac: paceResult.ksMac,
      ssc: paceResult.ssc,
    );
  }

  void _skipCieDg2(CieSession session) {
    session.dg2Error =
        'Lettura foto DG2 sospesa per rendere la lettura NFC più stabile';
    _debugLog('DG2 skip: lettura foto sospesa');
  }

  Future<void> _readOptionalCieDg2(
    ApduTag apduTag,
    SmSession secureMessaging,
    CieSession session,
  ) async {
    try {
      final dg2 = await _traceStep(
        'CIE DG2 read',
        () => _fileReader.readDataGroup(
          apduTag: apduTag,
          fid: 0x0102,
          secureMessaging: secureMessaging,
        ),
      );
      session.addRecoveredDataGroup(
        name: 'DG2',
        fid: 0x0102,
        length: dg2.length,
      );
      CieDg2Parser.parse(dg2, session);
      _debugLog('CIE DG2 parsed: bytes=${dg2.length}');
    } catch (error) {
      session.dg2Error = error.toString();
      _debugLog('DG2 skip: $error');
    }
  }

  Future<void> _readOptionalCieDg11(
    ApduTag apduTag,
    SmSession secureMessaging,
    CieSession session,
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
      session.addRecoveredDataGroup(
        name: 'DG11',
        fid: 0x010B,
        length: dg11.length,
      );
      CieDg11Parser.parse(dg11, session);
      _debugLog('CIE DG11 parsed: bytes=${dg11.length}');
    } catch (error) {
      session.dg11Error = error.toString();
      _debugLog('DG11 skip: $error');
    }
  }

  void _skipPassportDg2(PassportSession session) {
    session.dg2Error =
        'Lettura foto DG2 sospesa per rendere la lettura NFC più stabile';
    _debugLog('Passport DG2 skip: lettura foto sospesa');
  }

  Future<void> _readOptionalPassportDg2(
    ApduTag apduTag,
    SmSession secureMessaging,
    PassportSession session,
  ) async {
    try {
      final dg2 = await _traceStep(
        'Passport DG2 read',
        () => _fileReader.readDataGroup(
          apduTag: apduTag,
          fid: 0x0102,
          secureMessaging: secureMessaging,
        ),
      );
      session.addRecoveredDataGroup(
        name: 'DG2',
        fid: 0x0102,
        length: dg2.length,
      );
      CieDg2Parser.parse(dg2, session);
      _debugLog('Passport DG2 parsed: bytes=${dg2.length}');
    } catch (error) {
      session.dg2Error = error.toString();
      _debugLog('Passport DG2 skip: $error');
    }
  }

  Future<void> _readOptionalPassportDg11(
    ApduTag apduTag,
    SmSession secureMessaging,
    PassportSession session,
  ) async {
    try {
      final dg11 = await _traceStep(
        'Passport DG11 read',
        () => _fileReader.readDataGroup(
          apduTag: apduTag,
          fid: 0x010B,
          secureMessaging: secureMessaging,
        ),
      );
      session.addRecoveredDataGroup(
        name: 'DG11',
        fid: 0x010B,
        length: dg11.length,
      );
      PassportDg11Parser.parse(dg11, session);
      _debugLog('Passport DG11 parsed: bytes=${dg11.length}');
    } catch (error) {
      session.dg11Error = _isFileNotFoundError(error)
          ? 'DG11 non presente sul documento'
          : error.toString();
      _debugLog('Passport DG11 skip: $error');
    }
  }

  bool _isFileNotFoundError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('sw=6a82');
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
