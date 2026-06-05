import 'package:flutter/foundation.dart';
import 'package:pointycastle/block/des_base.dart';
import 'package:pointycastle/export.dart';

import 'mrtd_apdu.dart';
import 'tlv_helper.dart';

/// Secure Messaging session for MRTD commands.
///
/// The session contains the encryption key, MAC key, and send sequence counter
/// produced by PACE or BAC. It can protect outgoing APDUs and verify/decrypt
/// protected card responses.
class SmSession {
  /// Session encryption key.
  final Uint8List ksEnc;

  /// Session MAC key.
  final Uint8List ksMac;

  /// Send Sequence Counter. It is mutated for every protected command/response.
  final Uint8List ssc;

  SmSession({required this.ksEnc, required this.ksMac, required this.ssc});

  /// Wraps a plain APDU command using MRTD Secure Messaging.
  Uint8List protectCommand(Uint8List command) {
    _incrementSsc();
    final cla = command[0];
    final ins = command[1];
    final p1 = command[2];
    final p2 = command[3];

    Uint8List? commandData;
    int? le;
    if (command.length == 5) {
      le = command[4];
    } else if (command.length > 5) {
      final lc = command[4];
      commandData = command.sublist(5, 5 + lc);
      if (command.length == 5 + lc + 1) {
        le = command[5 + lc];
      }
    }

    final smCla = (cla & 0xF8) | 0x0C;
    final header = Uint8List.fromList([smCla, ins, p1, p2]);

    final List<int> do87;
    if (commandData != null && commandData.isNotEmpty) {
      final encrypted = _enc(ksEnc, Uint8List(8), _pad(commandData));
      do87 = [0x87, encrypted.length + 1, 0x01, ...encrypted];
    } else {
      do87 = [];
    }

    final do97 = le != null ? [0x97, 0x01, le] : <int>[];
    final mac = _mac(
      ksMac,
      _pad(Uint8List.fromList([...ssc, ..._pad(header), ...do87, ...do97])),
    );
    final do8e = [0x8E, 0x08, ...mac];
    final body = [...do87, ...do97, ...do8e];

    return Uint8List.fromList([...header, body.length, ...body, 0x00]);
  }

  /// Verifies and unwraps a protected APDU response.
  SmResponse unwrapResponse(ApduResponse response) {
    _incrementSsc();
    final outerSw = response.statusWord;
    if (outerSw != 0x9000 && outerSw != 0x6282) {
      throw Exception('SM response: SW=${outerSw.toRadixString(16)}');
    }

    List<int> rawDo87 = [];
    List<int> rawDo99 = [];
    List<int> rxMac = [];
    int offset = 0;
    final payload = response.payload;

    while (offset < payload.length) {
      final tag = payload[offset++];
      if (offset >= payload.length) {
        break;
      }

      int length;
      if (payload[offset] < 0x80) {
        length = payload[offset++];
      } else {
        final byteCount = payload[offset++] & 0x7F;
        length = 0;
        for (int i = 0; i < byteCount; i++) {
          length = (length << 8) | payload[offset++];
        }
      }

      if (offset + length > payload.length) {
        break;
      }

      final value = payload.sublist(offset, offset + length);
      offset += length;
      if (tag == 0x87) {
        rawDo87 = List.from(value);
      } else if (tag == 0x99) {
        rawDo99 = List.from(value);
      } else if (tag == 0x8E) {
        rxMac = List.from(value);
      }
    }

    final do87 = rawDo87.isNotEmpty
        ? [0x87, ...TlvHelper.encodeLength(rawDo87.length), ...rawDo87]
        : <int>[];
    final do99 = rawDo99.isNotEmpty
        ? [0x99, ...TlvHelper.encodeLength(rawDo99.length), ...rawDo99]
        : <int>[];
    final expectedMac = _mac(
      ksMac,
      _pad(Uint8List.fromList([...ssc, ...do87, ...do99])),
    );
    if (!_bytesEqual(expectedMac, rxMac)) {
      throw Exception('SM: MAC risposta non valido');
    }

    Uint8List decrypted = Uint8List(0);
    if (rawDo87.isNotEmpty) {
      decrypted = _unpad(
        _dec(ksEnc, Uint8List(8), Uint8List.fromList(rawDo87.sublist(1))),
      );
    }

    final sw = rawDo99.length == 2 ? (rawDo99[0] << 8) | rawDo99[1] : outerSw;
    return SmResponse(data: decrypted, sw: sw);
  }

  void _incrementSsc() {
    for (int i = ssc.length - 1; i >= 0; i--) {
      ssc[i] = (ssc[i] + 1) & 0xFF;
      if (ssc[i] != 0) {
        break;
      }
    }
  }

  Uint8List _enc(Uint8List key, Uint8List iv, Uint8List data) {
    final cipher = CBCBlockCipher(DESedeEngine())
      ..init(true, ParametersWithIV(KeyParameter(_k24(key)), iv));
    final output = Uint8List(data.length);
    for (int i = 0; i < data.length; i += 8) {
      cipher.processBlock(data, i, output, i);
    }
    return output;
  }

  Uint8List _dec(Uint8List key, Uint8List iv, Uint8List data) {
    final cipher = CBCBlockCipher(DESedeEngine())
      ..init(false, ParametersWithIV(KeyParameter(_k24(key)), iv));
    final output = Uint8List(data.length);
    for (int i = 0; i < data.length; i += 8) {
      cipher.processBlock(data, i, output, i);
    }
    return output;
  }

  Uint8List _mac(Uint8List key, Uint8List paddedData) {
    final k1 = key.sublist(0, 8);
    final k2 = key.sublist(8, 16);
    final d1 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    final d2 = _SingleDesEngine()..init(false, Uint8List.fromList(k2));
    final d3 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    var block = Uint8List(8);

    for (int i = 0; i < paddedData.length; i += 8) {
      final xored = Uint8List(8);
      for (int j = 0; j < 8; j++) {
        xored[j] = paddedData[i + j] ^ block[j];
      }
      d1.processBlock(xored, 0, block, 0);
    }

    final tmp = Uint8List(8);
    d2.processBlock(block, 0, tmp, 0);
    final mac = Uint8List(8);
    d3.processBlock(tmp, 0, mac, 0);
    return mac;
  }

  Uint8List _pad(Uint8List data) {
    final padding = 8 - (data.length % 8);
    final output = Uint8List(data.length + padding);
    output.setAll(0, data);
    output[data.length] = 0x80;
    return output;
  }

  Uint8List _unpad(Uint8List data) {
    for (int i = data.length - 1; i >= 0; i--) {
      if (data[i] == 0x80) {
        return data.sublist(0, i);
      }
      if (data[i] != 0x00) {
        break;
      }
    }
    return data;
  }

  Uint8List _k24(Uint8List key) {
    return Uint8List.fromList([...key, ...key.sublist(0, 8)]);
  }

  bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}

/// Plain response data recovered from a Secure Messaging response.
class SmResponse {
  /// Decrypted response data.
  final Uint8List data;

  /// Status word carried by DO99, or the outer APDU status word as fallback.
  final int sw;

  const SmResponse({required this.data, required this.sw});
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
