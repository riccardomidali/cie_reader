import 'package:flutter/services.dart';

class Jpeg2000Service {
  static const MethodChannel _channel = MethodChannel('cie/jpeg2000');

  static Future<Uint8List> decodeToPng(Uint8List jpeg2000Bytes) async {
    final decoded = await _channel.invokeMethod<Uint8List>('decodeToPng', jpeg2000Bytes);
    if (decoded == null || decoded.isEmpty) {
      throw Exception('Decodifica JPEG2000 fallita');
    }
    return decoded;
  }
}
