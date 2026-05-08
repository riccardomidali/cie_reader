import 'dart:convert';
import 'dart:typed_data';

import 'package:cie_reader/models/cie_session.dart';
import 'package:cie_reader/services/mrtd_pace_service.dart';
import 'package:cie_reader/services/nfc_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CieSession', () {
    test('tracks recovered data groups', () {
      final session = CieSession(can: '123456');

      session.addRecoveredDataGroup(name: 'DG1', fid: 0x0101, length: 90);
      session.addRecoveredDataGroup(name: 'DG11', fid: 0x010B, length: 42);

      expect(session.recoveredDataGroups, hasLength(2));
      expect(session.recoveredDataGroups.first.name, 'DG1');
      expect(session.recoveredDataGroups.first.fid, 0x0101);
      expect(session.recoveredDataGroups.first.length, 90);
      expect(session.recoveredDataGroups.last.name, 'DG11');
    });
  });

  group('MrtdPaceService', () {
    test('derives CAN key seed from normalized ASCII input', () {
      final service = MrtdPaceService();

      expect(service.deriveCanKeySeed('123456'), utf8.encode('123456'));
    });

    test('derives deterministic 3DES keys with odd parity', () {
      final service = MrtdPaceService();
      final seed = Uint8List.fromList(utf8.encode('123456'));

      final key1 = service.derive3DesKey(seed, 1);
      final key2 = service.derive3DesKey(seed, 2);
      final key3 = service.derive3DesKey(seed, 3);

      expect(_hex(key1), 'F7BFBAA2C1DCEFE3EC4A7CD9EA0DC2CB');
      expect(_hex(key2), '7A3B16E3FE261A974A6BEC51CECE469D');
      expect(_hex(key3), '581568CDA83D64209DCDB9570232610E');
      expect([...key1, ...key2, ...key3], everyElement(_hasOddParity));
    });
  });

  group('CieDg1Parser', () {
    test('parses TD1 MRZ fields from DG1', () {
      final session = CieSession(can: '123456');
      final dg1 = _tlv(
        [0x61],
        [
          ..._tlv([0x5F, 0x1F], utf8.encode(_td1Mrz())),
        ],
      );

      CieDg1Parser.parse(dg1, session);

      expect(session.documentCode, 'I');
      expect(session.issuingState, 'ITA');
      expect(session.documentNumber, 'ZZ00000ZZ');
      expect(session.dateOfBirth, '800101');
      expect(session.gender, 'M');
      expect(session.dateOfExpiry, '300101');
      expect(session.nationality, 'ITA');
      expect(session.lastName, 'ROSSI');
      expect(session.firstName, 'MARIO LUIGI');
    });

    test('ignores malformed MRZ without mutating the session', () {
      final session = CieSession(can: '123456');
      final dg1 = _tlv(
        [0x61],
        [
          ..._tlv([0x5F, 0x1F], utf8.encode('TOO_SHORT')),
        ],
      );

      CieDg1Parser.parse(dg1, session);

      expect(session.documentNumber, isNull);
      expect(session.firstName, isNull);
      expect(session.lastName, isNull);
    });
  });

  group('CieDg2Parser', () {
    test('extracts JPEG image from nested biometric data block', () {
      final session = CieSession(can: '123456');
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02]);
      final bdb = Uint8List.fromList([...List<int>.filled(46, 0x00), ...jpeg]);
      final dg2 = _tlv(
        [0x7F, 0x61],
        [
          ..._tlv(
            [0x7F, 0x60],
            [
              ..._tlv([0x5F, 0x2E], bdb),
            ],
          ),
        ],
      );

      CieDg2Parser.parse(dg2, session);

      expect(session.photoFormat, 'JPEG');
      expect(session.photoByteLength, jpeg.length);
      expect(session.photoBase64, base64Encode(jpeg));
    });

    test('finds JPEG2000 image by magic bytes fallback', () {
      final session = CieSession(can: '123456');
      final jp2 = Uint8List.fromList([
        0x00,
        0x00,
        0x00,
        0x0C,
        0x6A,
        0x50,
        0x20,
        0x20,
        0xAA,
      ]);
      final dg2 = Uint8List.fromList([0x01, 0x02, 0x03, ...jp2]);

      CieDg2Parser.parse(dg2, session);

      expect(session.photoFormat, 'JPEG2000');
      expect(session.photoByteLength, jp2.length);
      expect(session.photoBase64, base64Encode(jp2));
    });
  });

  group('CieDg11Parser', () {
    test('parses additional personal details', () {
      final session = CieSession(can: '123456');
      final dg11 = _tlv(
        [0x6B],
        [
          ..._tlv([0x5F, 0x0E], utf8.encode('ROSSI<<MARIO<LUIGI')),
          ..._tlv([0x5F, 0x2B], utf8.encode('19800101')),
          ..._tlv([0x5F, 0x11], utf8.encode('ROMA')),
          ..._tlv([0x5F, 0x42], utf8.encode('VIA<ROMA<1<ROMA<RM')),
          ..._tlv([0x5F, 0x10], utf8.encode('TSTTST00A00Z000Z')),
        ],
      );

      CieDg11Parser.parse(dg11, session);

      expect(session.fullName, 'ROSSI<<MARIO<LUIGI');
      expect(session.fullLastName, 'ROSSI');
      expect(session.fullFirstName, 'MARIO LUIGI');
      expect(session.fullDateOfBirth, '19800101');
      expect(session.placeOfBirth, 'ROMA');
      expect(session.address, 'VIA ROMA 1 ROMA RM');
      expect(session.taxCode, 'TSTTST00A00Z000Z');
    });
  });
}

String _td1Mrz() {
  final line1 = 'I<ITAZZ00000ZZ0<<<<<<<<<<<<<<<';
  final line2 = '8001014M3001019ITA<<<<<<<<<<<0';
  final line3 = 'ROSSI<<MARIO<LUIGI<<<<<<<<<<<<';

  assert(line1.length == 30);
  assert(line2.length == 30);
  assert(line3.length == 30);

  return '$line1$line2$line3';
}

Uint8List _tlv(List<int> tag, List<int> value) {
  return Uint8List.fromList([...tag, ..._encodeLength(value.length), ...value]);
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

String _hex(Iterable<int> bytes) {
  return bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
}

Matcher get _hasOddParity => predicate<int>((byte) {
  var ones = 0;
  var value = byte;
  while (value > 0) {
    ones += value & 1;
    value >>= 1;
  }
  return ones.isOdd;
}, 'has odd parity');
