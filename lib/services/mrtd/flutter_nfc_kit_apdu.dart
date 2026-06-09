import 'package:flutter/foundation.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';

import 'mrtd_apdu.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint('[NFC APDU ${DateTime.now().toIso8601String()}] $message');
  }
}

String _hexByte(int value) => value.toRadixString(16).padLeft(2, '0');

String _commandSummary(Uint8List data) {
  if (data.length < 4) {
    return 'malformed len=${data.length}';
  }

  final lc = data.length > 5 ? data[4] : null;
  final le = data.length == 5 ? data[4] : null;
  return 'cla=0x${_hexByte(data[0])} '
      'ins=0x${_hexByte(data[1])} '
      'p1=0x${_hexByte(data[2])} '
      'p2=0x${_hexByte(data[3])} '
      'len=${data.length}'
      '${lc == null ? '' : ' lc=$lc'}'
      '${le == null ? '' : ' le=$le'}';
}

/// APDU adapter backed by `flutter_nfc_kit`.
class FlutterNfcKitApduTag implements ApduTag {
  static var _nextCommandId = 0;

  final Duration timeout;

  const FlutterNfcKitApduTag({this.timeout = const Duration(seconds: 30)});

  @override
  Future<ApduResponse> sendCommandRaw(Uint8List data) async {
    final commandId = ++_nextCommandId;
    final stopwatch = Stopwatch()..start();
    _debugLog(
      '#$commandId send ${_commandSummary(data)} '
      'timeout=${timeout.inSeconds}s',
    );

    try {
      final response = await FlutterNfcKit.transceive<Uint8List>(
        data,
        timeout: timeout,
      );
      if (response.length < 2) {
        throw Exception('APDU risposta < 2 byte');
      }

      final apduResponse = ApduResponse(
        payload: Uint8List.sublistView(response, 0, response.length - 2),
        statusWord1: response[response.length - 2],
        statusWord2: response[response.length - 1],
      );
      _debugLog(
        '#$commandId recv sw=0x${apduResponse.statusWord.toRadixString(16)} '
        'payloadLen=${apduResponse.payload.length} '
        'totalLen=${response.length} '
        'elapsed=${stopwatch.elapsedMilliseconds}ms',
      );
      return apduResponse;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        _debugLog(
          '#$commandId failed after ${stopwatch.elapsedMilliseconds}ms: $error',
        );
        debugPrintStack(
          label: '[NFC APDU] stack trace',
          stackTrace: stackTrace,
          maxFrames: 12,
        );
      }
      rethrow;
    }
  }
}
