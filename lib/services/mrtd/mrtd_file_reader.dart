import 'package:flutter/foundation.dart';

import 'mrtd_apdu.dart';
import 'secure_messaging.dart';

/// Reads files from the MRTD application once access control is complete.
///
/// This class only selects the MRTD application and reads raw Data Group bytes.
/// It deliberately does not parse DG contents, so the same reader can be reused
/// by CIE, passport, or future document-specific parsers.
class MrtdFileReader {
  static const _mrtdAid = [0xA0, 0x00, 0x00, 0x02, 0x47, 0x10, 0x01];

  /// Selects the MRTD application AID.
  ///
  /// Pass [secureMessaging] when the document requires protected messaging for
  /// application selection. Leave it null for plain selection before BAC.
  Future<void> selectMrtdApplication({
    required ApduTag apduTag,
    SmSession? secureMessaging,
  }) async {
    final command = Uint8List.fromList([
      0x00,
      0xA4,
      0x04,
      0x0C,
      _mrtdAid.length,
      ..._mrtdAid,
    ]);

    final response = await apduTag.sendCommandRaw(
      secureMessaging?.protectCommand(command) ?? command,
    );
    final sw =
        secureMessaging?.unwrapResponse(response).sw ?? response.statusWord;
    if (sw != 0x9000) {
      throw Exception('SELECT MRTD AID: SW=${sw.toRadixString(16)}');
    }
  }

  /// Reads a complete Data Group by file identifier.
  ///
  /// The command is sent through Secure Messaging because MRTD DG files are read
  /// after PACE or BAC has established a protected session.
  Future<Uint8List> readDataGroup({
    required ApduTag apduTag,
    required int fid,
    required SmSession secureMessaging,
  }) async {
    final selectResponse = await apduTag.sendCommandRaw(
      secureMessaging.protectCommand(
        Uint8List.fromList([
          0x00,
          0xA4,
          0x02,
          0x0C,
          0x02,
          (fid >> 8) & 0xFF,
          fid & 0xFF,
        ]),
      ),
    );
    final selected = secureMessaging.unwrapResponse(selectResponse);
    if (selected.sw != 0x9000) {
      throw Exception(
        'SELECT DG ${fid.toRadixString(16)}: SW=${selected.sw.toRadixString(16)}',
      );
    }

    final data = <int>[];
    var offset = 0;
    while (true) {
      final readResponse = await apduTag.sendCommandRaw(
        secureMessaging.protectCommand(
          Uint8List.fromList([
            0x00,
            0xB0,
            (offset >> 8) & 0xFF,
            offset & 0xFF,
            0xE0,
          ]),
        ),
      );
      final result = secureMessaging.unwrapResponse(readResponse);
      if (result.sw == 0x9000 || result.sw == 0x6282) {
        data.addAll(result.data);
        if (result.sw == 0x6282 || result.data.length < 0xE0) {
          break;
        }
        offset += result.data.length;
      } else {
        throw Exception(
          'READ BINARY DG ${fid.toRadixString(16)} @$offset: SW=${result.sw.toRadixString(16)}',
        );
      }
    }

    return Uint8List.fromList(data);
  }
}
