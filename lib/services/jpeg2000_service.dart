import 'package:flutter/services.dart';

/// Platform-channel wrapper for JPEG2000 decoding.
///
/// MRTD DG2 photos are often encoded as JPEG2000, which Flutter cannot render
/// natively on every platform. The current Android implementation decodes the
/// bytes to PNG through the `cie/jpeg2000` method channel.
class Jpeg2000Service {
  static const MethodChannel _channel = MethodChannel('cie/jpeg2000');

  /// Decodes JPEG2000 bytes into PNG bytes.
  static Future<Uint8List> decodeToPng(Uint8List jpeg2000Bytes) async {
    final decoded = await _channel.invokeMethod<Uint8List>(
      'decodeToPng',
      jpeg2000Bytes,
    );
    if (decoded == null || decoded.isEmpty) {
      throw Exception('Decodifica JPEG2000 fallita');
    }
    return decoded;
  }
}
