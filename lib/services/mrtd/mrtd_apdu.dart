import 'package:flutter/foundation.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/platform_tags.dart';

/// Minimal APDU transport contract used by MRTD authentication services.
///
/// PACE and other protocol implementations should depend on this abstraction
/// instead of depending directly on `nfc_manager`, so they can be reused with
/// another APDU source in tests or in a different platform layer.
abstract class MrtdApduTransceiver {
  /// Sends a raw APDU command and returns the raw response bytes, including SW1
  /// and SW2 as the final two bytes.
  Future<Uint8List> transceive(Uint8List command);
}

/// Normalized APDU tag interface used by MRTD services.
///
/// The concrete tag can be backed by Android `IsoDep`, iOS `Iso7816`, or any
/// future implementation that can exchange raw APDU commands.
abstract class ApduTag {
  /// Sends a raw APDU command and returns a parsed payload/status response.
  Future<ApduResponse> sendCommandRaw(Uint8List data);

  /// Builds the best APDU adapter supported by the discovered NFC tag.
  static ApduTag? from(NfcTag tag) {
    final iso7816 = Iso7816.from(tag);
    if (iso7816 != null) {
      return Iso7816ApduTag(iso7816);
    }

    final isoDep = IsoDep.from(tag);
    if (isoDep != null) {
      return IsoDepApduTag(isoDep);
    }

    return null;
  }
}

/// Adapts [ApduTag] to the byte-oriented transceiver used by PACE.
class MrtdApduTransceiverAdapter implements MrtdApduTransceiver {
  final ApduTag _tag;

  MrtdApduTransceiverAdapter(this._tag);

  @override
  Future<Uint8List> transceive(Uint8List command) async {
    final response = await _tag.sendCommandRaw(command);
    return Uint8List.fromList([
      ...response.payload,
      response.statusWord1,
      response.statusWord2,
    ]);
  }
}

/// APDU adapter for Android-style ISO-DEP tags.
class IsoDepApduTag implements ApduTag {
  final IsoDep _dep;

  IsoDepApduTag(this._dep);

  @override
  Future<ApduResponse> sendCommandRaw(Uint8List data) async {
    final response = await _dep.transceive(data: data);
    if (response.length < 2) {
      throw Exception('APDU risposta < 2 byte');
    }

    return ApduResponse(
      payload: Uint8List.sublistView(response, 0, response.length - 2),
      statusWord1: response[response.length - 2],
      statusWord2: response[response.length - 1],
    );
  }
}

/// APDU adapter for iOS-style ISO 7816 tags.
class Iso7816ApduTag implements ApduTag {
  final Iso7816 _iso;

  Iso7816ApduTag(this._iso);

  @override
  Future<ApduResponse> sendCommandRaw(Uint8List data) async {
    final response = await _iso.sendCommandRaw(data);
    return ApduResponse(
      payload: response.payload,
      statusWord1: response.statusWord1,
      statusWord2: response.statusWord2,
    );
  }
}

/// Parsed APDU response with data payload and status word.
class ApduResponse {
  /// Response body without SW1/SW2.
  final Uint8List payload;

  /// First status byte returned by the card.
  final int statusWord1;

  /// Second status byte returned by the card.
  final int statusWord2;

  const ApduResponse({
    required this.payload,
    required this.statusWord1,
    required this.statusWord2,
  });

  /// Combined 16-bit status word.
  int get statusWord => (statusWord1 << 8) | statusWord2;
}
