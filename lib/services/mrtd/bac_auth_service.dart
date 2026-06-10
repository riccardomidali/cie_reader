import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pointycastle/block/des_base.dart';
import 'package:pointycastle/export.dart';

import '../../models/passport_scan_model.dart';
import '../mrtd_key_derivation_service.dart';
import 'mrtd_apdu.dart';
import 'secure_messaging.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint('[MRTD BAC ${DateTime.now().toIso8601String()}] $message');
  }
}

String _swHex(int sw) => '0x${sw.toRadixString(16).padLeft(4, '0')}';

/// Performs Basic Access Control for passport chips.
///
/// BAC derives access keys from TD3 MRZ data, authenticates the terminal and the
/// chip, and returns a Secure Messaging session that can be used to read MRTD
/// files.
class BacAuthService {
  /// Runs BAC for [scanModel] over the provided APDU tag.
  ///
  /// The [scanModel] must contain complete TD3 MRZ lines because the BAC key
  /// seed is derived from document number, date of birth, and expiry date.
  Future<SmSession> performBac({
    required ApduTag apduTag,
    required PassportScanModel scanModel,
  }) {
    return performBacWithMrzInformation(
      apduTag: apduTag,
      mrzInformation: scanModel.bacKeySeedText,
    );
  }

  /// Runs BAC using precomputed MRZ information.
  ///
  /// The string must be `document number + check digit`, `date of birth +
  /// check digit`, and `date of expiry + check digit`, concatenated in that
  /// order. This works for TD1 and TD3 as long as the MRZ information string is
  /// built from the correct MRZ fields.
  Future<SmSession> performBacWithMrzInformation({
    required ApduTag apduTag,
    required String mrzInformation,
  }) async {
    final stopwatch = Stopwatch()..start();
    _debugLog('BAC start: mrzInformationLength=${mrzInformation.length}');
    final mrzInformationBytes = Uint8List.fromList(
      ascii.encode(mrzInformation),
    );
    final keySeed = Uint8List.sublistView(
      SHA1Digest().process(mrzInformationBytes),
      0,
      16,
    );
    final keyDerivationService = MrtdKeyDerivationService();
    final kEnc = keyDerivationService.derive3DesKey(keySeed, 1);
    final kMac = keyDerivationService.derive3DesKey(keySeed, 2);

    final challengeResponse = await apduTag.sendCommandRaw(
      Uint8List.fromList([0x00, 0x84, 0x00, 0x00, 0x08]),
    );
    final challengeSw = challengeResponse.statusWord;
    _debugLog(
      'BAC GET CHALLENGE response: sw=${_swHex(challengeSw)} '
      'payloadLen=${challengeResponse.payload.length}',
    );
    if (challengeSw != 0x9000 || challengeResponse.payload.length != 8) {
      throw Exception('GET CHALLENGE: SW=${challengeSw.toRadixString(16)}');
    }

    final rndIcc = challengeResponse.payload;
    final rndIfd = _randomBytes(8);
    final kIfd = _randomBytes(16);
    final ifdPlain = Uint8List.fromList([...rndIfd, ...rndIcc, ...kIfd]);
    final eIfd = _des3Cbc(kEnc, ifdPlain, encrypt: true);
    final mIfd = _retailMac(kMac, eIfd);

    final authResponse = await apduTag.sendCommandRaw(
      Uint8List.fromList([
        0x00,
        0x82,
        0x00,
        0x00,
        0x28,
        ...eIfd,
        ...mIfd,
        0x28,
      ]),
    );
    final authSw = authResponse.statusWord;
    _debugLog(
      'BAC EXTERNAL AUTHENTICATE response: sw=${_swHex(authSw)} '
      'payloadLen=${authResponse.payload.length}',
    );
    if (authSw != 0x9000 || authResponse.payload.length < 40) {
      throw Exception('EXTERNAL AUTHENTICATE: SW=${authSw.toRadixString(16)}');
    }

    final eIcc = Uint8List.sublistView(authResponse.payload, 0, 32);
    final mIcc = Uint8List.sublistView(authResponse.payload, 32, 40);
    final expectedMac = _retailMac(kMac, eIcc);
    if (!_eqBytes(mIcc, expectedMac)) {
      throw Exception('BAC: MAC risposta non valido');
    }

    final iccPlain = _des3Cbc(kEnc, eIcc, encrypt: false);
    if (!_eqBytes(Uint8List.sublistView(iccPlain, 0, 8), rndIcc) ||
        !_eqBytes(Uint8List.sublistView(iccPlain, 8, 16), rndIfd)) {
      throw Exception('BAC: challenge risposta non valido');
    }

    final kIcc = Uint8List.sublistView(iccPlain, 16, 32);
    final sessionSeed = Uint8List(16);
    for (var i = 0; i < sessionSeed.length; i++) {
      sessionSeed[i] = kIfd[i] ^ kIcc[i];
    }

    final ksEnc = keyDerivationService.derive3DesKey(sessionSeed, 1);
    final ksMac = keyDerivationService.derive3DesKey(sessionSeed, 2);
    final ssc = Uint8List.fromList([
      ...rndIcc.sublist(4, 8),
      ...rndIfd.sublist(4, 8),
    ]);

    _debugLog('BAC complete in ${stopwatch.elapsedMilliseconds}ms');
    return SmSession(ksEnc: ksEnc, ksMac: ksMac, ssc: ssc);
  }

  Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  Uint8List _des3Cbc(Uint8List key, Uint8List data, {required bool encrypt}) {
    final cipher = CBCBlockCipher(DESedeEngine())
      ..init(encrypt, ParametersWithIV(KeyParameter(_k24(key)), Uint8List(8)));
    final output = Uint8List(data.length);
    for (var offset = 0; offset < data.length; offset += 8) {
      cipher.processBlock(data, offset, output, offset);
    }
    return output;
  }

  Uint8List _retailMac(Uint8List key, Uint8List data) {
    final padded = _iso9797Pad(data);
    final k1 = key.sublist(0, 8);
    final k2 = key.sublist(8, 16);
    final d1 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    final d2 = _SingleDesEngine()..init(false, Uint8List.fromList(k2));
    final d3 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    var block = Uint8List(8);

    for (var offset = 0; offset < padded.length; offset += 8) {
      final xored = Uint8List(8);
      for (var i = 0; i < 8; i++) {
        xored[i] = padded[offset + i] ^ block[i];
      }
      d1.processBlock(xored, 0, block, 0);
    }

    final tmp = Uint8List(8);
    d2.processBlock(block, 0, tmp, 0);
    final mac = Uint8List(8);
    d3.processBlock(tmp, 0, mac, 0);
    return mac;
  }

  Uint8List _iso9797Pad(Uint8List data) {
    final padding = 8 - (data.length % 8);
    final output = Uint8List(data.length + padding);
    output.setAll(0, data);
    output[data.length] = 0x80;
    return output;
  }

  Uint8List _k24(Uint8List key) {
    return Uint8List.fromList([...key, ...key.sublist(0, 8)]);
  }

  bool _eqBytes(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

class _SingleDesEngine extends DesBase {
  late List<int> _workingKey;

  void init(bool forEncryption, Uint8List key) {
    if (key.length != 8) {
      throw ArgumentError('DES key must be 8 bytes');
    }
    _workingKey = generateWorkingKey(forEncryption, key);
  }

  int processBlock(
    Uint8List input,
    int inputOffset,
    Uint8List output,
    int outputOffset,
  ) {
    desFunc(_workingKey, input, inputOffset, output, outputOffset);
    return DesBase.BLOCK_SIZE;
  }
}
