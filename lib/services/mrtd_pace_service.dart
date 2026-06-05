import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pointycastle/block/des_base.dart';
import 'package:pointycastle/export.dart';

import 'mrtd/mrtd_apdu.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

/// Password reference used by PACE MSE:Set AT.
enum PacePasswordType {
  /// MRZ password reference.
  mrz(0x01),

  /// CAN password reference.
  can(0x02);

  final int reference;

  const PacePasswordType(this.reference);
}

/// Performs PACE authentication for MRTD/CIE documents.
///
/// The service depends only on [MrtdApduTransceiver], so it can run over NFC,
/// a test double, or any future APDU transport. The current implementation
/// supports the DH-GM 3DES variant used by the target CIE flow.
class MrtdPaceService {
  /// Runs PACE using the supplied password and returns session keys for Secure
  /// Messaging.
  Future<MrtdSecureSession> performPace({
    required MrtdApduTransceiver transceiver,
    required String password,
    PacePasswordType passwordType = PacePasswordType.can,
  }) async {
    final normalizedPassword = password.trim().toUpperCase();
    if (normalizedPassword.isEmpty) {
      throw Exception('Password PACE mancante');
    }

    final paceKeySeed = switch (passwordType) {
      PacePasswordType.can => deriveCanKeySeed(normalizedPassword),
      PacePasswordType.mrz => deriveMrzKeySeed(normalizedPassword),
    };

    final cardAccess = await _readCardAccess(transceiver);
    _debugLog('CardAccess hex: ${_bytesToHex(cardAccess)}');
    _debugLog('CardAccess length: ${cardAccess.length}');

    final securityInfo = _extractPaceSecurityInfo(cardAccess);
    if (securityInfo == null) {
      throw Exception('PACEInfo non trovato in EF.CardAccess');
    }

    final paceVariant = _resolvePaceVariant(securityInfo.oid);
    final dhParams = _resolveDhDomainParameters(
      securityInfo.oid,
      securityInfo.parameterId,
    );
    _debugLog('PACE: tentativo con K_pi counter=3');
    final kpi = derive3DesKey(paceKeySeed, 3);

    await _mseSetAt(
      transceiver,
      oid: securityInfo.oid,
      parameterId: securityInfo.parameterId,
      passwordReference: passwordType.reference,
    );

    final encryptedNonce = await _generalAuthenticateStep1(transceiver);
    final decryptedNonce = _decryptNonce(kpi, encryptedNonce);
    _debugLog('PACE: nonce decifrato: ${_bytesToHex(decryptedNonce)}');

    switch (paceVariant) {
      case _PaceVariant.dhGm3DesCbcCbc:
        _debugLog('PACE: avvio GA step 2');
        final step2 = await _generalAuthenticateStep2DhGm(
          transceiver,
          dhParams,
          decryptedNonce,
        );
        _debugLog('PACE: GA step 2 completato');

        _debugLog('PACE: avvio GA step 3');
        final step3 = await _generalAuthenticateStep3DhGm(
          transceiver,
          dhParams,
          step2.mappedGenerator,
        );
        _debugLog('PACE: GA step 3 completato');

        _debugLog('PACE: avvio GA step 4');
        return await _generalAuthenticateStep4DhGm(
          transceiver,
          dhParams,
          step3,
          securityInfo.oid,
        );
    }
  }

  /// Converts the normalized CAN into the PACE password seed.
  Uint8List deriveCanKeySeed(String can) {
    return Uint8List.fromList(utf8.encode(can));
  }

  /// Derives the PACE MRZ key seed from the MRZ information string.
  Uint8List deriveMrzKeySeed(String mrzInformation) {
    final digest = SHA1Digest().process(
      Uint8List.fromList(ascii.encode(mrzInformation)),
    );
    return Uint8List.sublistView(digest, 0, 16);
  }

  /// Derives a 3DES key with odd parity from [seed] and the key [counter].
  Uint8List derive3DesKey(Uint8List seed, int counter) {
    final data = Uint8List(seed.length + 4);
    data.setAll(0, seed);
    data[seed.length + 3] = counter;

    final digest = SHA1Digest();
    final hash = Uint8List(digest.digestSize);
    digest.update(data, 0, data.length);
    digest.doFinal(hash, 0);

    final key = hash.sublist(0, 16);
    for (int i = 0; i < key.length; i++) {
      key[i] = _adjustParity(key[i]);
    }
    return key;
  }

  Future<void> _mseSetAt(
    MrtdApduTransceiver transceiver, {
    required Uint8List oid,
    required int? parameterId,
    required int passwordReference,
  }) async {
    final data = <int>[0x80, oid.length, ...oid, 0x83, 0x01, passwordReference];

    if (parameterId != null) {
      data.addAll([0x84, 0x01, parameterId & 0xFF]);
    }

    final response = await transceiver.transceive(
      Uint8List.fromList([0x00, 0x22, 0xC1, 0xA4, data.length, ...data]),
    );

    _ensureSuccess(response, 'MSE:Set AT');
  }

  Future<Uint8List> _generalAuthenticateStep1(
    MrtdApduTransceiver transceiver,
  ) async {
    final response = await transceiver.transceive(
      Uint8List.fromList([0x10, 0x86, 0x00, 0x00, 0x02, 0x7C, 0x00, 0x00]),
    );

    _ensureSuccess(response, 'GENERAL AUTHENTICATE step 1');

    final payload = response.sublist(0, response.length - 2);
    final tlv = _readTlv(payload, 0);
    if (tlv == null || !_bytesEqual(tlv.tag, const [0x7C])) {
      throw Exception('GA step 1: risposta non valida, atteso tag 7C');
    }

    final children = _parseChildren(tlv.value);
    for (final child in children) {
      if (_bytesEqual(child.tag, const [0x80])) {
        return Uint8List.fromList(child.value);
      }
    }

    throw Exception('GA step 1: encrypted nonce (tag 80) non trovato');
  }

  Future<_GaStep2Result> _generalAuthenticateStep2DhGm(
    MrtdApduTransceiver transceiver,
    _DhDomainParameters params,
    Uint8List nonce,
  ) async {
    final x1 = _randomBigIntBelow(params.q);
    final y1 = params.g.modPow(x1, params.p);
    final y1Bytes = _unsignedNoLeadingZero(y1);
    _debugLog('PACE: step 2 y1.length=${y1Bytes.length}');

    final responseData = await _generalAuthenticateExchange(
      transceiver,
      requestTag: 0x81,
      requestValue: y1Bytes,
      responseTag: 0x82,
      isLast: false,
      stepName: 'GENERAL AUTHENTICATE step 2',
    );

    final y2 = _bigIntFromUnsigned(responseData);
    final sharedSecret1 = y2.modPow(x1, params.p);

    final nonceInt = _bigIntFromUnsigned(nonce);
    final gPowNonce = params.g.modPow(nonceInt, params.p);
    final mappedGenerator = (gPowNonce * sharedSecret1) % params.p;

    _debugLog('PACE step2: y1=${_bytesToHex(y1Bytes)}');
    _debugLog('PACE step2: y2=${_bytesToHex(responseData)}');
    _debugLog(
      'PACE step2: H (sharedSecret1)=${_bytesToHex(_toFixedLengthBytes(sharedSecret1, params.byteLength))}',
    );
    _debugLog(
      'PACE step2: g^s=${_bytesToHex(_toFixedLengthBytes(gPowNonce, params.byteLength))}',
    );
    _debugLog(
      'PACE step2: G̃=${_bytesToHex(_toFixedLengthBytes(mappedGenerator, params.byteLength))}',
    );

    return _GaStep2Result(
      pcdMappingPublicValue: y1Bytes,
      piccMappingPublicValue: Uint8List.fromList(responseData),
      mappedGenerator: mappedGenerator,
      privateKey1: x1,
      sharedSecret1: sharedSecret1,
    );
  }

  Future<_GaStep3Result> _generalAuthenticateStep3DhGm(
    MrtdApduTransceiver transceiver,
    _DhDomainParameters params,
    BigInt mappedGenerator,
  ) async {
    final x2 = _randomBigIntBelow(params.q);
    final y3 = mappedGenerator.modPow(x2, params.p);
    final y3Bytes = _unsignedNoLeadingZero(y3);
    _debugLog('PACE: step 3 y3.length=${y3Bytes.length}');

    final responseData = await _generalAuthenticateExchange(
      transceiver,
      requestTag: 0x83,
      requestValue: y3Bytes,
      responseTag: 0x84,
      isLast: false,
      stepName: 'GENERAL AUTHENTICATE step 3',
    );

    _debugLog('PACE step3: y3=${_bytesToHex(y3Bytes)}');
    _debugLog('PACE step3: y4=${_bytesToHex(responseData)}');

    return _GaStep3Result(
      pcdEphemeralPublicValue: y3Bytes,
      piccEphemeralPublicValue: Uint8List.fromList(responseData),
      privateKey2: x2,
    );
  }

  Future<MrtdSecureSession> _generalAuthenticateStep4DhGm(
    MrtdApduTransceiver transceiver,
    _DhDomainParameters params,
    _GaStep3Result step3,
    Uint8List oid,
  ) async {
    final piccEphemeralPub = _bigIntFromUnsigned(
      step3.piccEphemeralPublicValue,
    );
    final sharedSecret = piccEphemeralPub.modPow(step3.privateKey2, params.p);
    final kSeed = _toFixedLengthBytes(sharedSecret, params.byteLength);
    _debugLog('PACE: step 4 kSeed.length=${kSeed.length}');

    final ksEnc = derive3DesKey(kSeed, 1);
    final ksMac = derive3DesKey(kSeed, 2);

    _debugLog('PACE step4: K (sharedSecret)=${_bytesToHex(kSeed)}');
    _debugLog('PACE step4: KSenc=${_bytesToHex(ksEnc)}');
    _debugLog('PACE step4: KSmac=${_bytesToHex(ksMac)}');
    _debugLog(
      'PACE step4: tokenInput_piccPub=${_bytesToHex(step3.piccEphemeralPublicValue)}',
    );

    final tPcd = _computePaceToken(ksMac, step3.piccEphemeralPublicValue, oid);
    _debugLog('PACE: step 4 tPcd=${_bytesToHex(tPcd)}');

    late final Uint8List tPiccBytes;
    try {
      tPiccBytes = await _generalAuthenticateExchange(
        transceiver,
        requestTag: 0x85,
        requestValue: tPcd,
        responseTag: 0x86,
        isLast: true,
        stepName: 'GENERAL AUTHENTICATE step 4',
      );
    } catch (error) {
      final message = error.toString();
      if (message.contains('SW=6300')) {
        throw Exception(
          'PACE step 4 rifiutato dalla carta (SW=6300): token non valido. '
          'Causa probabile: password PACE errata o letta male via OCR.',
        );
      }
      rethrow;
    }

    _debugLog('PACE: step 4 tPicc=${_bytesToHex(tPiccBytes)}');

    final expectedTPicc = _computePaceToken(
      ksMac,
      step3.pcdEphemeralPublicValue,
      oid,
    );
    _debugLog('PACE: step 4 expectedTPicc=${_bytesToHex(expectedTPicc)}');
    if (!_bytesEqual(tPiccBytes, expectedTPicc)) {
      throw Exception(
        'PACE: verifica token PICC fallita — CAN errato o carta non autentica',
      );
    }

    return MrtdSecureSession(ksEnc: ksEnc, ksMac: ksMac, ssc: Uint8List(8));
  }

  Uint8List _computePaceToken(
    Uint8List ksMac,
    Uint8List ephemeralPub,
    Uint8List oid,
  ) {
    final inner = <int>[
      0x06,
      ..._encodeLength(oid.length),
      ...oid,
      0x84,
      ..._encodeLength(ephemeralPub.length),
      ...ephemeralPub,
    ];
    final data = Uint8List.fromList([
      0x7F,
      0x49,
      ..._encodeLength(inner.length),
      ...inner,
    ]);
    return _computeRetailMac(ksMac, data);
  }

  Uint8List _computeRetailMac(Uint8List key, Uint8List data) {
    final k1 = key.sublist(0, 8);
    final k2 = key.sublist(8, 16);
    final padded = _pad8(data);
    final des1 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    final des2 = _SingleDesEngine()..init(false, Uint8List.fromList(k2));
    final des3 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));

    Uint8List iv = Uint8List(8);
    for (int i = 0; i < padded.length; i += 8) {
      final block = Uint8List(8);
      for (int j = 0; j < 8; j++) {
        block[j] = padded[i + j] ^ iv[j];
      }
      des1.processBlock(block, 0, iv, 0);
    }
    final tmp = Uint8List(8);
    des2.processBlock(iv, 0, tmp, 0);
    final mac = Uint8List(8);
    des3.processBlock(tmp, 0, mac, 0);
    return mac;
  }

  Uint8List _pad8(Uint8List data) {
    final padLen = 8 - (data.length % 8);
    final padded = Uint8List(data.length + padLen);
    padded.setAll(0, data);
    padded[data.length] = 0x80;
    return padded;
  }

  Future<Uint8List> _generalAuthenticateExchange(
    MrtdApduTransceiver transceiver, {
    required int requestTag,
    required Uint8List requestValue,
    required int responseTag,
    required bool isLast,
    required String stepName,
  }) async {
    final dynAuthData = _encodeDynamicAuthenticationData(
      requestTag,
      requestValue,
    );

    final response = await _transceiveGeneralAuthenticate(
      transceiver,
      dynAuthData,
      isLast: isLast,
    );

    _ensureSuccess(response, stepName);

    final payload = response.sublist(0, response.length - 2);
    final tlv = _readTlv(payload, 0);
    if (tlv == null || !_bytesEqual(tlv.tag, const [0x7C])) {
      throw Exception('$stepName: risposta non valida, atteso tag 7C');
    }

    final children = _parseChildren(tlv.value);
    for (final child in children) {
      if (_bytesEqual(child.tag, [responseTag])) {
        return Uint8List.fromList(child.value);
      }
    }

    throw Exception(
      '$stepName: tag di risposta ${responseTag.toRadixString(16)} non trovato',
    );
  }

  Future<Uint8List> _transceiveGeneralAuthenticate(
    MrtdApduTransceiver transceiver,
    Uint8List dynAuthData, {
    required bool isLast,
  }) async {
    const maxChunkLength = 0xE0;

    _debugLog('GA: dynAuthData.length=${dynAuthData.length}, isLast=$isLast');
    if (dynAuthData.length > maxChunkLength) {
      _debugLog(
        'GA: dynAuthData supera 0xE0 (${dynAuthData.length}); invio un solo APDU extended-length '
        'per evitare 6A80 dovuti al chunking del template 7C',
      );
    }

    final cla = isLast ? 0x00 : 0x10;
    final apdu = _buildIsoApdu(
      cla: cla,
      ins: 0x86,
      p1: 0x00,
      p2: 0x00,
      data: dynAuthData,
      le: 0,
    );

    _debugLog('GA single APDU len=${apdu.length} cla=${cla.toRadixString(16)}');
    _debugLog('GA single APDU: ${_bytesToHex(apdu)}');

    final response = await transceiver.transceive(apdu);
    final sw = _statusWord(response);
    _debugLog(
      'GA single response SW=${sw.toRadixString(16)} len=${response.length}',
    );
    return response;
  }

  Uint8List _encodeDynamicAuthenticationData(int tag, Uint8List value) {
    final encoded = <int>[tag, ..._encodeLength(value.length), ...value];
    return Uint8List.fromList([
      0x7C,
      ..._encodeLength(encoded.length),
      ...encoded,
    ]);
  }

  List<int> _encodeLength(int length) {
    if (length < 0x80) {
      return [length];
    }

    final bytes = <int>[];
    var value = length;
    while (value > 0) {
      bytes.insert(0, value & 0xFF);
      value >>= 8;
    }
    return [0x80 | bytes.length, ...bytes];
  }

  Uint8List _buildIsoApdu({
    required int cla,
    required int ins,
    required int p1,
    required int p2,
    required Uint8List data,
    int? le,
  }) {
    if (data.length <= 255) {
      return Uint8List.fromList([
        cla,
        ins,
        p1,
        p2,
        data.length,
        ...data,
        if (le != null) (le & 0xFF),
      ]);
    }

    final apdu = <int>[
      cla,
      ins,
      p1,
      p2,
      0x00,
      (data.length >> 8) & 0xFF,
      data.length & 0xFF,
      ...data,
    ];

    if (le != null) {
      apdu.addAll([(le >> 8) & 0xFF, le & 0xFF]);
    }

    return Uint8List.fromList(apdu);
  }

  Uint8List _decryptNonce(Uint8List kpi, Uint8List encryptedNonce) {
    final key24 = kpi.length == 16
        ? Uint8List.fromList([...kpi, ...kpi.sublist(0, 8)])
        : Uint8List.fromList(kpi);

    final cipher = CBCBlockCipher(DESedeEngine())
      ..init(false, ParametersWithIV(KeyParameter(key24), Uint8List(8)));

    final output = Uint8List(encryptedNonce.length);
    for (int i = 0; i < encryptedNonce.length; i += 8) {
      cipher.processBlock(encryptedNonce, i, output, i);
    }
    return output;
  }

  _PaceVariant _resolvePaceVariant(Uint8List oid) {
    final oidHex = _bytesToHex(oid).toUpperCase();

    switch (oidHex) {
      case '04007F00070202040101':
        return _PaceVariant.dhGm3DesCbcCbc;
      default:
        throw UnsupportedError('OID PACE non supportato: $oidHex');
    }
  }

  _DhDomainParameters _resolveDhDomainParameters(
    Uint8List oid,
    int? parameterId,
  ) {
    final oidHex = _bytesToHex(oid).toUpperCase();

    if (oidHex != '04007F00070202040101') {
      throw UnsupportedError(
        'OID PACE non ancora gestito per GA step 2/3: $oidHex',
      );
    }

    if (parameterId == null) {
      throw UnsupportedError(
        'parameterId assente: impossibile risolvere i parametri DH standardizzati',
      );
    }

    switch (parameterId) {
      case 2:
        return _DhDomainParameters(
          id: 2,
          name: '2048-bit MODP / 256-bit subgroup',
          p: _bigIntFromHex(
            '87A8E61DB4B6663CFFBBD19C651959998CEEF608660DD0F25D2CEED4435E3B00'
            'E00DF8F1D61957D4FAF7DF4561B2AA3016C3D91134096FAA3BF4296D830E9A7C'
            '209E0C6497517ABD5A8A9D306BCF67ED91F9E6725B4758C022E0B1EF4275BF7B'
            '6C5BFC11D45F9088B941F54EB1E59BB8BC39A0BF12307F5C4FDB70C581B23F76'
            'B63ACAE1CAA6B7902D52526735488A0EF13C6D9A51BFA4AB3AD8347796524D8E'
            'F6A167B5A41825D967E144E5140564251CCACB83E6B486F6B3CA3F7971506026'
            'C0B857F689962856DED4010ABD0BE621C3A3960A54E710C375F26375D7014103'
            'A4B54330C198AF126116D2276E11715F693877FAD7EF09CADB094AE91E1A1597',
          ),
          g: _bigIntFromHex(
            '3FB32C9B73134D0B2E77506660EDBD484CA7B18F21EF205407F4793A1A0BA125'
            '10DBC15077BE463FFF4FED4AAC0BB555BE3A6C1B0C6B47B1BC3773BF7E8C6F62'
            '901228F8C28CBB18A55AE31341000A650196F931C77A57F2DDF463E5E9EC144B'
            '777DE62AAAB8A8628AC376D282D6ED3864E67982428EBC831D14348F6F2F9193'
            'B5045AF2767164E1DFC967C1FB3F2E55A4BD1BFFE83B9C80D052B985D182EA0A'
            'DB2A3B7313D3FE14C8484B1E052588B9B7D2BBD2DF016199ECD06E1557CD0915'
            'B3353BBB64E0EC377FD028370DF92B52C7891428CDC67EB6184B523D1DB246C3'
            '2F63078490F00EF8D647D148D47954515E2327CFEF98C582664B4C0F6CC41659',
          ),
          q: _bigIntFromHex(
            '8CF83642A709A097B447997640129DA299B1A47D1EB3750BA308B0FE64F5FBD3',
          ),
          byteLength: 256,
        );
      default:
        throw UnsupportedError(
          'parameterId non ancora gestito per GA step 2/3: $parameterId',
        );
    }
  }

  Future<Uint8List> _readCardAccess(MrtdApduTransceiver transceiver) async {
    await _selectMasterFile(transceiver);
    await _selectFile(transceiver, const [0x01, 0x1C]);
    return _readBinaryAll(transceiver);
  }

  Future<void> _selectMasterFile(MrtdApduTransceiver transceiver) async {
    final response = await transceiver.transceive(
      Uint8List.fromList([0x00, 0xA4, 0x00, 0x0C, 0x02, 0x3F, 0x00]),
    );
    _ensureSuccess(response, 'SELECT MF 3F00');
  }

  Future<void> _selectFile(
    MrtdApduTransceiver transceiver,
    List<int> fid,
  ) async {
    final response = await transceiver.transceive(
      Uint8List.fromList([0x00, 0xA4, 0x02, 0x0C, 0x02, ...fid]),
    );
    _ensureSuccess(response, 'SELECT FILE ${_bytesToHex(fid)}');
  }

  Future<Uint8List> _readBinaryAll(MrtdApduTransceiver transceiver) async {
    final bytes = <int>[];
    var offset = 0;
    const chunkSize = 0xE0;

    while (true) {
      final response = await transceiver.transceive(
        Uint8List.fromList([
          0x00,
          0xB0,
          (offset >> 8) & 0xFF,
          offset & 0xFF,
          chunkSize,
        ]),
      );

      final sw = _statusWord(response);
      final payload = response.sublist(0, response.length - 2);

      if (sw != 0x9000 && sw != 0x6282) {
        throw Exception(
          'READ BINARY fallito a offset $offset: SW=${sw.toRadixString(16)}',
        );
      }

      bytes.addAll(payload);
      if (sw == 0x6282 || payload.length < chunkSize) {
        break;
      }
      offset += payload.length;
    }

    return Uint8List.fromList(bytes);
  }

  _PaceSecurityInfo? _extractPaceSecurityInfo(Uint8List cardAccess) {
    final topLevel = _parseChildren(cardAccess);

    for (final tlv in topLevel) {
      if (_bytesEqual(tlv.tag, const [0x31])) {
        final infos = _parseChildren(tlv.value);
        for (final info in infos) {
          final parsed = _parsePaceInfoSequence(info);
          if (parsed != null) return parsed;
        }
      }

      final parsed = _parsePaceInfoSequence(tlv);
      if (parsed != null) return parsed;
    }

    return null;
  }

  _PaceSecurityInfo? _parsePaceInfoSequence(_SimpleTlv tlv) {
    if (!_bytesEqual(tlv.tag, const [0x30])) return null;

    final inner = _parseChildren(tlv.value);
    if (inner.length < 2) return null;
    if (!_bytesEqual(inner[0].tag, const [0x06])) return null;

    final oid = inner[0].value;
    if (!_isPaceOid(oid)) return null;

    int? version;
    int? parameterId;

    if (inner.length >= 2 && _bytesEqual(inner[1].tag, const [0x02])) {
      version = _decodeInteger(inner[1].value);
    }
    if (inner.length >= 3 && _bytesEqual(inner[2].tag, const [0x02])) {
      parameterId = _decodeInteger(inner[2].value);
    }

    return _PaceSecurityInfo(
      oid: Uint8List.fromList(oid),
      version: version,
      parameterId: parameterId,
    );
  }

  bool _isPaceOid(Uint8List oid) {
    final hex = _bytesToHex(oid).toUpperCase();
    return hex.startsWith('04007F0007020204');
  }

  int _decodeInteger(Uint8List bytes) {
    var value = 0;
    for (final b in bytes) {
      value = (value << 8) | b;
    }
    return value;
  }

  List<_SimpleTlv> _parseChildren(Uint8List data) {
    final children = <_SimpleTlv>[];
    var offset = 0;
    while (offset < data.length) {
      final tlv = _readTlv(data, offset);
      if (tlv == null) break;
      children.add(_SimpleTlv(tag: tlv.tag, value: tlv.value));
      offset = tlv.nextOffset;
    }
    return children;
  }

  _ParsedTlv? _readTlv(Uint8List data, int offset) {
    if (offset >= data.length) return null;

    final tagRead = _readTag(data, offset);
    if (tagRead == null) return null;
    final tag = Uint8List.sublistView(data, offset, tagRead.nextOffset);

    final lengthRead = _readLength(data, tagRead.nextOffset);
    if (lengthRead == null) return null;

    final valueStart = lengthRead.nextOffset;
    final valueEnd = valueStart + lengthRead.length;
    if (valueEnd > data.length) return null;

    return _ParsedTlv(
      tag: Uint8List.fromList(tag),
      value: Uint8List.sublistView(data, valueStart, valueEnd),
      nextOffset: valueEnd,
    );
  }

  _TagRead? _readTag(Uint8List data, int offset) {
    if (offset >= data.length) return null;

    var cursor = offset + 1;
    if ((data[offset] & 0x1F) == 0x1F) {
      while (cursor < data.length) {
        final byte = data[cursor++];
        if ((byte & 0x80) == 0) break;
      }
      if (cursor > data.length) return null;
    }

    return _TagRead(cursor);
  }

  _LengthRead? _readLength(Uint8List data, int offset) {
    if (offset >= data.length) return null;

    final first = data[offset];
    if ((first & 0x80) == 0) {
      return _LengthRead(first, offset + 1);
    }

    final byteCount = first & 0x7F;
    if (byteCount == 0 || offset + 1 + byteCount > data.length) {
      return null;
    }

    var length = 0;
    for (int i = 0; i < byteCount; i++) {
      length = (length << 8) | data[offset + 1 + i];
    }
    return _LengthRead(length, offset + 1 + byteCount);
  }

  void _ensureSuccess(Uint8List response, String context) {
    final sw = _statusWord(response);
    if (sw != 0x9000) {
      throw Exception('$context fallito: SW=${sw.toRadixString(16)}');
    }
  }

  int _statusWord(Uint8List response) {
    if (response.length < 2) {
      throw Exception('Risposta APDU non valida: meno di 2 byte');
    }
    return (response[response.length - 2] << 8) | response[response.length - 1];
  }

  bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String _bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  int _adjustParity(int byte) {
    int b = byte & 0xFE;
    int parity = 0;
    for (int i = 1; i < 8; i++) {
      parity ^= (b >> i) & 1;
    }
    return b | (parity == 0 ? 1 : 0);
  }

  BigInt _randomBigIntBelow(BigInt upperExclusive) {
    final rnd = Random.secure();
    final bitLength = upperExclusive.bitLength;
    final byteLength = (bitLength + 7) ~/ 8;

    while (true) {
      final bytes = Uint8List.fromList(
        List<int>.generate(byteLength, (_) => rnd.nextInt(256)),
      );
      final candidate = _bigIntFromUnsigned(bytes);
      if (candidate > BigInt.zero && candidate < upperExclusive) {
        return candidate;
      }
    }
  }

  Uint8List _unsignedNoLeadingZero(BigInt value) {
    if (value == BigInt.zero) return Uint8List.fromList([0x00]);
    var hex = value.toRadixString(16);
    if (hex.length.isOdd) {
      hex = '0$hex';
    }
    return Uint8List.fromList(_hexToBytes(hex));
  }

  Uint8List _toFixedLengthBytes(BigInt value, int byteLength) {
    final hex = value.toRadixString(16).padLeft(byteLength * 2, '0');
    return Uint8List.fromList(_hexToBytes(hex));
  }

  BigInt _bigIntFromUnsigned(Uint8List bytes) {
    if (bytes.isEmpty) return BigInt.zero;
    return BigInt.parse(_bytesToHex(bytes), radix: 16);
  }

  BigInt _bigIntFromHex(String hex) {
    return BigInt.parse(hex, radix: 16);
  }

  List<int> _hexToBytes(String hex) {
    final normalized = hex.replaceAll(RegExp(r'\s+'), '');
    final out = <int>[];
    for (int i = 0; i < normalized.length; i += 2) {
      out.add(int.parse(normalized.substring(i, i + 2), radix: 16));
    }
    return out;
  }
}

enum _PaceVariant { dhGm3DesCbcCbc }

class _GaStep2Result {
  final Uint8List pcdMappingPublicValue;
  final Uint8List piccMappingPublicValue;
  final BigInt mappedGenerator;
  final BigInt privateKey1;
  final BigInt sharedSecret1;

  const _GaStep2Result({
    required this.pcdMappingPublicValue,
    required this.piccMappingPublicValue,
    required this.mappedGenerator,
    required this.privateKey1,
    required this.sharedSecret1,
  });
}

class _GaStep3Result {
  final Uint8List pcdEphemeralPublicValue;
  final Uint8List piccEphemeralPublicValue;
  final BigInt privateKey2;

  const _GaStep3Result({
    required this.pcdEphemeralPublicValue,
    required this.piccEphemeralPublicValue,
    required this.privateKey2,
  });
}

class _DhDomainParameters {
  final int id;
  final String name;
  final BigInt p;
  final BigInt g;
  final BigInt q;
  final int byteLength;

  const _DhDomainParameters({
    required this.id,
    required this.name,
    required this.p,
    required this.g,
    required this.q,
    required this.byteLength,
  });
}

/// Secure Messaging material produced by PACE.
class MrtdSecureSession {
  /// Session encryption key.
  final Uint8List ksEnc;

  /// Session MAC key.
  final Uint8List ksMac;

  /// Initial Send Sequence Counter.
  final Uint8List ssc;

  const MrtdSecureSession({
    required this.ksEnc,
    required this.ksMac,
    required this.ssc,
  });
}

class _PaceSecurityInfo {
  final Uint8List oid;
  final int? version;
  final int? parameterId;

  const _PaceSecurityInfo({
    required this.oid,
    required this.version,
    required this.parameterId,
  });
}

class _SimpleTlv {
  final Uint8List tag;
  final Uint8List value;

  const _SimpleTlv({required this.tag, required this.value});
}

class _ParsedTlv {
  final Uint8List tag;
  final Uint8List value;
  final int nextOffset;

  const _ParsedTlv({
    required this.tag,
    required this.value,
    required this.nextOffset,
  });
}

class _TagRead {
  final int nextOffset;

  const _TagRead(this.nextOffset);
}

class _LengthRead {
  final int length;
  final int nextOffset;

  const _LengthRead(this.length, this.nextOffset);
}

class _SingleDesEngine extends DesBase {
  late List<int> _workingKey;

  void init(bool forEncryption, Uint8List key) {
    if (key.length != 8) {
      throw ArgumentError('DES key size must be 8 bytes.');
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
