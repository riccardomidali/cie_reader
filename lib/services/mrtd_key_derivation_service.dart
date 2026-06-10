import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Derives MRTD access keys from MRZ information.
class MrtdKeyDerivationService {
  /// Derives the MRZ key seed from the MRZ information string.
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

  int _adjustParity(int byte) {
    int b = byte & 0xFE;
    int parity = 0;
    for (int i = 1; i < 8; i++) {
      parity ^= (b >> i) & 1;
    }
    return b | (parity == 0 ? 1 : 0);
  }
}
