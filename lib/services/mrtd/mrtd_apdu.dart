import 'package:flutter/foundation.dart';

/// Minimal APDU transport contract used by MRTD authentication services.
///
/// Authentication and file-reading code should depend on this abstraction
/// instead of depending directly on a platform plugin, so it can be reused with
/// another APDU source in tests or in a different platform layer.
abstract class MrtdApduTransceiver {
  /// Sends a raw APDU command and returns the raw response bytes, including SW1
  /// and SW2 as the final two bytes.
  Future<Uint8List> transceive(Uint8List command);
}

/// Normalized APDU tag interface used by MRTD services.
///
/// The concrete tag can be backed by any plugin that can exchange raw APDU
/// commands.
abstract class ApduTag {
  /// Sends a raw APDU command and returns a parsed payload/status response.
  Future<ApduResponse> sendCommandRaw(Uint8List data);
}

/// Adapts [ApduTag] to the byte-oriented transceiver used by authentication
/// services.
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
