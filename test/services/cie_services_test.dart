import 'dart:convert';
import 'dart:typed_data';

import 'package:cie_reader/models/cie_scan_model.dart';
import 'package:cie_reader/models/document_reader_result_model.dart';
import 'package:cie_reader/models/passport_scan_model.dart';
import 'package:cie_reader/services/mrtd/dg_parsers.dart';
import 'package:cie_reader/services/mrtd_key_derivation_service.dart';
import 'package:cie_reader/services/mrz_scan_parser_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mrz_parser/mrz_parser.dart';

void main() {
  group('CieScanModel', () {
    test('builds BAC MRZ information from TD1 lines', () {
      final scanModel = CieScanModel.fromMrz(mrzLines: _td1MrzLines());

      expect(scanModel.mrzKeySeedText, 'ZZ00000ZZ080010143001019');
      expect(scanModel.data.firstName, isNull);
      expect(scanModel.data.lastName, isNull);
      expect(scanModel.data.dateOfBirth, isNull);
      expect(scanModel.data.taxCode, isNull);
    });

    test('builds a final CIE result with retained fields only', () {
      final scanModel = CieScanModel.fromMrz(mrzLines: _td1MrzLines());
      scanModel.data.firstName = 'MARIO LUIGI';
      scanModel.data.lastName = 'ROSSI';
      scanModel.data.dateOfBirth = DateTime(1980, 1, 1);
      scanModel.data.taxCode = 'TSTTST00A00Z000Z';

      final result = scanModel.toResult();

      expect(result, isA<CieDocumentReaderResultModel>());
      expect(result.firstName, 'MARIO LUIGI');
      expect(result.lastName, 'ROSSI');
      expect(result.dateOfBirth, DateTime(1980, 1, 1));
      expect(result.taxCode, 'TSTTST00A00Z000Z');
    });
  });

  group('MrtdKeyDerivationService', () {
    test('derives MRZ key seed from MRZ information', () {
      final service = MrtdKeyDerivationService();

      expect(
        _hex(service.deriveMrzKeySeed('ZZ00000ZZ080010143001019')),
        'A6B5C96F2FE9D92273451532383C0014',
      );
    });

    test('derives deterministic 3DES keys with odd parity', () {
      final service = MrtdKeyDerivationService();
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

  group('MrzScanParserService', () {
    test('builds a CIE scan model from a TD1 MRZ scanner result', () {
      final service = MrzScanParserService();
      final result = MRZParser.parse(_td1MrzLines());

      final scanModel = service.parseCieResult(result);

      expect(scanModel.mrzLines, _td1MrzLines());
      expect(scanModel.mrzKeySeedText, 'ZZ00000ZZ080010143001019');
    });

    test('accepts CIE TD1 MRZ starting with C<', () {
      final service = MrzScanParserService();
      final lines = _td1MrzLines();
      final cDocumentLines = ['C${lines[0].substring(1)}', lines[1], lines[2]];
      final result = MRZParser.parse(cDocumentLines);

      final scanModel = service.parseCieResult(result);

      expect(scanModel.mrzLines, cDocumentLines);
      expect(scanModel.mrzKeySeedText, 'ZZ00000ZZ080010143001019');
    });

    test('rejects non-CIE MRZ results for the CIE flow', () {
      final service = MrzScanParserService();
      final result = MRZParser.parse(_td3MrzLines());

      expect(
        () => service.parseCieResult(result),
        throwsA(isA<MrzScanParserException>()),
      );
    });

    test('builds a passport scan model from TD3 MRZ without retained data', () {
      final service = MrzScanParserService();
      final result = MRZParser.parse(_td3MrzLines());

      final scanModel = service.parsePassportResult(result);

      expect(scanModel.mrzLines, _td3MrzLines());
      expect(scanModel.data.lastName, isNull);
      expect(scanModel.data.firstName, isNull);
      expect(scanModel.data.dateOfBirth, isNull);
    });

    test('builds a CIE scan model from raw TD1 scanner text', () {
      final service = MrzScanParserService();

      final scanModel = service.tryParseCieText('''
Carta identita
${_td1MrzLines()[0]}
${_td1MrzLines()[1]}
${_td1MrzLines()[2]}
''');

      expect(scanModel, isNotNull);
      expect(scanModel!.mrzLines, _td1MrzLines());
      expect(scanModel.mrzKeySeedText, 'ZZ00000ZZ080010143001019');
    });

    test('builds a CIE scan model from compact raw TD1 scanner text', () {
      final service = MrzScanParserService();

      final scanModel = service.tryParseCieText(
        'header ${_td1MrzLines().join()} footer',
      );

      expect(scanModel, isNotNull);
      expect(scanModel!.mrzLines, _td1MrzLines());
    });

    test('builds a CIE scan model from split TD1 scanner fragments', () {
      final service = MrzScanParserService();

      final scanModel = service.tryParseCieText('''
Codice fiscale
Noise before MRZ
ROSSI<<MARIO<LUIGI<<<
I<ITAZZ00000ZZ0<<<
8001014M3001019ITA
''');

      expect(scanModel, isNotNull);
      expect(scanModel!.mrzLines, _td1MrzLines());
      expect(scanModel.mrzKeySeedText, 'ZZ00000ZZ080010143001019');
    });

    test('builds a CIE scan model from device TD1 scanner fragments', () {
      final service = MrzScanParserService();

      final scanModel = service.tryParseCieText('''
CoocE FsCALE
MOLRCR020140142L
MIDALI<<RICCARD0<<<
C<ITACA35345 KA0<<<
0202147M3202148ITA<<<<<<<«<<<4
<<<<
''');

      expect(scanModel, isNotNull);
      expect(scanModel!.mrzLines[0].substring(0, 15), 'C<ITACA35345KA0');
      expect(scanModel.mrzLines[1].substring(0, 18), '0202147M3202148ITA');
      expect(scanModel.mrzKeySeedText, 'CA35345KA002021473202148');
    });

    test('builds a passport scan model from raw TD3 without retained data', () {
      final service = MrzScanParserService();

      final scanModel = service.tryParsePassportText('''
Passport
${_td3MrzLines()[0]}
${_td3MrzLines()[1]}
''');

      expect(scanModel, isNotNull);
      expect(scanModel!.mrzLines, _td3MrzLines());
      expect(scanModel.data.lastName, isNull);
      expect(scanModel.data.firstName, isNull);
      expect(scanModel.data.dateOfBirth, isNull);
    });

    test('does not treat CIE label text as MRZ', () {
      final service = MrzScanParserService();
      const rawText =
          'N<<02<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<\n'
          'DATADINASCITA<DATEOFBIRTH<DALEDENALSSANCE<4<';

      expect(service.tryParseCieText(rawText), isNull);
      expect(service.hasLikelyTd1Text(rawText), isFalse);
    });
  });

  group('CieDg1Parser', () {
    test('parses TD1 MRZ fields from DG1', () {
      final scanModel = CieScanModel.fromMrz(mrzLines: _td1MrzLines());
      final dg1 = _tlv(
        [0x61],
        [
          ..._tlv([0x5F, 0x1F], utf8.encode(_td1Mrz())),
        ],
      );

      CieDg1Parser.parse(dg1, scanModel);

      expect(scanModel.data.dateOfBirth, DateTime(1980, 1, 1));
      expect(scanModel.data.lastName, 'ROSSI');
      expect(scanModel.data.firstName, 'MARIO LUIGI');
    });

    test('ignores malformed MRZ without mutating the scan model', () {
      final scanModel = CieScanModel.fromMrz(mrzLines: _td1MrzLines());
      final dg1 = _tlv(
        [0x61],
        [
          ..._tlv([0x5F, 0x1F], utf8.encode('TOO_SHORT')),
        ],
      );

      CieDg1Parser.parse(dg1, scanModel);

      expect(scanModel.data.dateOfBirth, isNull);
      expect(scanModel.data.firstName, isNull);
      expect(scanModel.data.lastName, isNull);
    });
  });

  group('CieDg11Parser', () {
    test('parses additional personal details', () {
      final scanModel = CieScanModel.fromMrz(mrzLines: _td1MrzLines());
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

      CieDg11Parser.parse(dg11, scanModel);

      expect(scanModel.data.lastName, 'ROSSI');
      expect(scanModel.data.firstName, 'MARIO LUIGI');
      expect(scanModel.data.dateOfBirth, DateTime(1980, 1, 1));
      expect(scanModel.data.taxCode, 'TSTTST00A00Z000Z');
    });
  });

  group('PassportScanModel', () {
    test('builds BAC MRZ information from TD3 line 2', () {
      final scanModel = PassportScanModel(mrzLines: _td3MrzLines());

      expect(scanModel.bacKeySeedText, 'L898902C3674081221204159');
      expect(scanModel.data.firstName, isNull);
      expect(scanModel.data.lastName, isNull);
      expect(scanModel.data.dateOfBirth, isNull);
    });

    test('builds a final passport result with retained fields only', () {
      final scanModel = PassportScanModel(mrzLines: _td3MrzLines());
      scanModel.data.firstName = 'ANNA MARIA';
      scanModel.data.lastName = 'ERIKSSON';
      scanModel.data.dateOfBirth = DateTime(1974, 8, 12);

      final result = scanModel.toResult();

      expect(result, isA<PassportDocumentReaderResultModel>());
      expect(result.firstName, 'ANNA MARIA');
      expect(result.lastName, 'ERIKSSON');
      expect(result.dateOfBirth, DateTime(1974, 8, 12));
    });
  });

  group('PassportDg1Parser', () {
    test('parses TD3 passport fields from DG1', () {
      final scanModel = PassportScanModel(mrzLines: _td3MrzLines());
      final dg1 = _tlv(
        [0x61],
        [
          ..._tlv([0x5F, 0x1F], utf8.encode(_td3MrzLines().join())),
        ],
      );

      PassportDg1Parser.parse(dg1, scanModel);

      expect(scanModel.data.lastName, 'ERIKSSON');
      expect(scanModel.data.firstName, 'ANNA MARIA');
      expect(scanModel.data.dateOfBirth, DateTime(1974, 8, 12));
    });
  });
}

String _td1Mrz() {
  return _td1MrzLines().join();
}

List<String> _td1MrzLines() {
  final line1 = 'I<ITAZZ00000ZZ0<<<<<<<<<<<<<<<';
  final line2 = '8001014M3001019ITA<<<<<<<<<<<2';
  final line3 = 'ROSSI<<MARIO<LUIGI<<<<<<<<<<<<';

  assert(line1.length == 30);
  assert(line2.length == 30);
  assert(line3.length == 30);

  return [line1, line2, line3];
}

List<String> _td3MrzLines() {
  const line1 = 'P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<';
  const line2 = 'L898902C36UTO7408122F1204159ZE184226B<<<<<10';

  assert(line1.length == 44);
  assert(line2.length == 44);

  return [line1, line2];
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
