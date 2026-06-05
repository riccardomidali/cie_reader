import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nfc_manager/nfc_manager.dart';

import '../models/cie_session.dart';
import '../models/passport_session.dart';
import 'mrtd/bac_auth_service.dart';
import 'mrtd/dg_parsers.dart';
import 'mrtd/mrtd_apdu.dart';
import 'mrtd/mrtd_file_reader.dart';
import 'mrtd/secure_messaging.dart';
import 'mrtd_pace_service.dart';

export 'mrtd/dg_parsers.dart';
export 'mrtd/mrtd_apdu.dart';
export 'mrtd/secure_messaging.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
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
  final MrtdPaceService _paceService;
  final BacAuthService _bacAuthService;
  final MrtdFileReader _fileReader;

  NfcService({
    MrtdPaceService? paceService,
    BacAuthService? bacAuthService,
    MrtdFileReader? fileReader,
  }) : _paceService = paceService ?? MrtdPaceService(),
       _bacAuthService = bacAuthService ?? BacAuthService(),
       _fileReader = fileReader ?? MrtdFileReader();

  /// Starts a CIE NFC session and reads DG1, DG2, and DG11 when available.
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
    final isAvailable = await NfcManager.instance.isAvailable();
    if (!isAvailable) {
      onError('NFC non disponibile su questo dispositivo');
      return;
    }

    NfcManager.instance.startSession(
      pollingOptions: {NfcPollingOption.iso14443},
      onDiscovered: (NfcTag tag) async {
        try {
          onStatus('Carta rilevata, preparazione accesso...');
          final apduTag = ApduTag.from(tag);
          if (apduTag == null) {
            onError('Tag NFC non compatibile');
            await NfcManager.instance.stopSession();
            return;
          }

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
          onStatus('DG1 letto, lettura foto...');

          await _readOptionalCieDg2(apduTag, secureMessaging, session);
          onStatus('Foto letta, lettura dati aggiuntivi...');

          await _readOptionalCieDg11(apduTag, secureMessaging, session);

          await NfcManager.instance.stopSession();
          onSuccess(session);
        } on PlatformException catch (error) {
          await NfcManager.instance.stopSession(errorMessage: error.message);
          onError(_mapPlatformException(error));
        } catch (error) {
          await NfcManager.instance.stopSession(errorMessage: error.toString());
          onError(error.toString());
        }
      },
    );
  }

  Future<SmSession> _establishCieSecureMessaging({
    required ApduTag apduTag,
    required CieSession session,
    required void Function(String message) onStatus,
  }) async {
    switch (session.accessKeyType) {
      case CieAccessKeyType.can:
        onStatus('Avvio PACE con CAN...');
        final secureMessaging = await _performPace(apduTag, session);
        onStatus('PACE completato, selezione AID MRTD...');
        await _fileReader.selectMrtdApplication(
          apduTag: apduTag,
          secureMessaging: secureMessaging,
        );
        return secureMessaging;
      case CieAccessKeyType.mrz:
        _debugLog('CIE BAC MRZ lines:\n${session.rawMrz ?? '-'}');
        _debugLog('CIE BAC MRZ key material: ${session.mrzKeySeedText}');
        onStatus('Selezione AID MRTD...');
        await _fileReader.selectMrtdApplication(apduTag: apduTag);
        onStatus('Avvio BAC con dati MRZ...');
        return _bacAuthService.performBacWithMrzInformation(
          apduTag: apduTag,
          mrzInformation: session.mrzKeySeedText,
        );
    }
  }

  /// Starts a passport NFC session and reads DG1, DG2, and DG11 when available.
  ///
  /// The input [session] must contain valid TD3 MRZ lines because BAC derives
  /// its access keys from MRZ data.
  Future<void> readPassport({
    required PassportSession session,
    required void Function(String message) onStatus,
    required void Function(PassportSession session) onSuccess,
    required void Function(String error) onError,
  }) async {
    final isAvailable = await NfcManager.instance.isAvailable();
    if (!isAvailable) {
      session.nfcAttempted = true;
      session.nfcError = 'NFC non disponibile su questo dispositivo';
      onError(session.nfcError!);
      return;
    }

    NfcManager.instance.startSession(
      pollingOptions: {NfcPollingOption.iso14443},
      onDiscovered: (NfcTag tag) async {
        session.nfcAttempted = true;
        try {
          onStatus('Passaporto rilevato, selezione AID MRTD...');
          final apduTag = ApduTag.from(tag);
          if (apduTag == null) {
            session.nfcError = 'Tag NFC non compatibile';
            onError(session.nfcError!);
            await NfcManager.instance.stopSession();
            return;
          }

          await _fileReader.selectMrtdApplication(apduTag: apduTag);
          onStatus('Avvio BAC con dati MRZ...');
          final secureMessaging = await _bacAuthService.performBac(
            apduTag: apduTag,
            session: session,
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

          onStatus('DG1 letto, lettura foto...');
          await _readOptionalPassportDg2(apduTag, secureMessaging, session);

          onStatus('Lettura dati aggiuntivi...');
          await _readOptionalPassportDg11(apduTag, secureMessaging, session);

          session.nfcCompleted = true;
          await NfcManager.instance.stopSession();
          onSuccess(session);
        } on PlatformException catch (error) {
          session.nfcError = _mapPlatformException(error);
          await NfcManager.instance.stopSession(errorMessage: error.message);
          onError(session.nfcError!);
        } catch (error) {
          session.nfcError = error.toString();
          await NfcManager.instance.stopSession(errorMessage: session.nfcError);
          onError(session.nfcError!);
        }
      },
    );
  }

  Future<SmSession> _performPace(ApduTag apduTag, CieSession session) async {
    _debugLog('CIE PACE access type: ${session.accessKeyType.name}');
    if (session.accessKeyType == CieAccessKeyType.mrz) {
      _debugLog('CIE PACE MRZ lines:\n${session.rawMrz ?? '-'}');
      _debugLog('CIE PACE MRZ key material: ${session.mrzKeySeedText}');
    } else {
      _debugLog('CIE PACE CAN: ${session.can ?? '-'}');
    }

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

  Future<void> _readOptionalCieDg2(
    ApduTag apduTag,
    SmSession secureMessaging,
    CieSession session,
  ) async {
    try {
      final dg2 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0102,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG2',
        fid: 0x0102,
        length: dg2.length,
      );
      CieDg2Parser.parse(dg2, session);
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
      final dg11 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x010B,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG11',
        fid: 0x010B,
        length: dg11.length,
      );
      CieDg11Parser.parse(dg11, session);
    } catch (error) {
      session.dg11Error = error.toString();
      _debugLog('DG11 skip: $error');
    }
  }

  Future<void> _readOptionalPassportDg2(
    ApduTag apduTag,
    SmSession secureMessaging,
    PassportSession session,
  ) async {
    try {
      final dg2 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x0102,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG2',
        fid: 0x0102,
        length: dg2.length,
      );
      CieDg2Parser.parse(dg2, session);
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
      final dg11 = await _fileReader.readDataGroup(
        apduTag: apduTag,
        fid: 0x010B,
        secureMessaging: secureMessaging,
      );
      session.addRecoveredDataGroup(
        name: 'DG11',
        fid: 0x010B,
        length: dg11.length,
      );
      PassportDg11Parser.parse(dg11, session);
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

    if (code == 'io_exception' && message.contains('tag was lost')) {
      return 'Connessione NFC persa. Tieni la CIE ferma sul retro del telefono e riprova.';
    }

    if (code == 'io_exception') {
      return 'Errore di comunicazione NFC. Tieni la CIE aderente al telefono e riprova.';
    }

    return error.message ?? error.toString();
  }
}
