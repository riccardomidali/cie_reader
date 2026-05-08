import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/platform_tags.dart';
import 'package:pointycastle/block/des_base.dart';
import 'package:pointycastle/export.dart';
import '../models/cie_session.dart';
import 'mrtd_pace_service.dart';

void _debugLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// NfcService
// ─────────────────────────────────────────────────────────────────────────────

class NfcService {
  Future<void> readCie({
    required CieSession session,
    required void Function(String message) onStatus,
    required void Function(CieSession session) onSuccess,
    required void Function(String error) onError,
  }) async {
    final isAvailable = await NfcManager.instance.isAvailable();
    if (!isAvailable) {
      onError('NFC non disponibile su questo dispositivo');
      return;
    }

    NfcManager.instance.startSession(
      pollingOptions: {NfcPollingOption.iso14443},
      onDiscovered: (NfcTag tag) async {
        try {
          onStatus('Carta rilevata, avvio PACE...');
          final apduTag = _ApduTag.from(tag);
          if (apduTag == null) {
            onError('Tag NFC non compatibile');
            await NfcManager.instance.stopSession();
            return;
          }

          // ── Step 1: PACE ──────────────────────────────────────────────────
          final paceResult = await _performPace(apduTag, session);
          final sm = SmSession(
            ksEnc: paceResult.ksEnc,
            ksMac: paceResult.ksMac,
            ssc: paceResult.ssc,
          );
          onStatus('PACE completato, selezione AID MRTD...');

          // ── Step 2: SELECT MRTD AID (con SM) ─────────────────────────────
          await _selectMrtdApplication(apduTag, sm);
          onStatus('AID selezionato, lettura DG1...');

          // ── Step 3: DG1 — MRZ ────────────────────────────────────────────
          final dg1 = await _readDataGroup(apduTag, 0x0101, sm);
          session.addRecoveredDataGroup(
            name: 'DG1',
            fid: 0x0101,
            length: dg1.length,
          );
          CieDg1Parser.parse(dg1, session);
          onStatus('DG1 letto, lettura foto...');

          // ── Step 4: DG2 — Foto ────────────────────────────────────────────
          try {
            final dg2 = await _readDataGroup(apduTag, 0x0102, sm);
            session.addRecoveredDataGroup(
              name: 'DG2',
              fid: 0x0102,
              length: dg2.length,
            );
            CieDg2Parser.parse(dg2, session);
          } catch (e) {
            session.dg2Error = e.toString();
            _debugLog('DG2 skip: $e');
          }
          onStatus('Foto letta, lettura dati aggiuntivi...');

          // ── Step 5: DG11 — Dati personali completi ───────────────────────
          try {
            final dg11 = await _readDataGroup(apduTag, 0x010B, sm);
            session.addRecoveredDataGroup(
              name: 'DG11',
              fid: 0x010B,
              length: dg11.length,
            );
            CieDg11Parser.parse(dg11, session);
          } catch (e) {
            session.dg11Error = e.toString();
            _debugLog('DG11 skip: $e');
          }

          await NfcManager.instance.stopSession();
          onSuccess(session);
        } on PlatformException catch (error) {
          await NfcManager.instance.stopSession(errorMessage: error.message);
          onError(_mapPlatformException(error));
        } catch (e) {
          await NfcManager.instance.stopSession(errorMessage: e.toString());
          onError(e.toString());
        }
      },
    );
  }

  Future<MrtdSecureSession> _performPace(
    _ApduTag apduTag,
    CieSession session,
  ) => MrtdPaceService().performPace(
    transceiver: _MrtdApduTransceiverAdapter(apduTag),
    can: session.can,
  );

  String _mapPlatformException(PlatformException error) {
    final code = error.code.toLowerCase();
    final message = (error.message ?? '').toLowerCase();

    if (code == 'io_exception' && message.contains('tag was lost')) {
      return 'Connessione NFC persa. Tieni la CIE ferma sul retro del telefono e riprova.';
    }

    if (code == 'io_exception') {
      return 'Errore di comunicazione NFC. Tieni la CIE aderente al telefono e riprova.';
    }

    return error.message ?? error.toString();
  }

  Future<void> _selectMrtdApplication(_ApduTag apduTag, SmSession sm) async {
    const aid = [0xA0, 0x00, 0x00, 0x02, 0x47, 0x10, 0x01];
    final cmd = Uint8List.fromList([
      0x00,
      0xA4,
      0x04,
      0x0C,
      aid.length,
      ...aid,
    ]);
    final resp = await apduTag.sendCommandRaw(sm.protectCommand(cmd));
    final result = sm._unwrapResponse(resp);
    if (result.sw != 0x9000) {
      throw Exception('SELECT MRTD AID: SW=${result.sw.toRadixString(16)}');
    }
  }

  Future<Uint8List> _readDataGroup(
    _ApduTag apduTag,
    int fid,
    SmSession sm,
  ) async {
    // SELECT file
    final selResp = await apduTag.sendCommandRaw(
      sm.protectCommand(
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
    final sel = sm._unwrapResponse(selResp);
    if (sel.sw != 0x9000) {
      throw Exception(
        'SELECT DG ${fid.toRadixString(16)}: SW=${sel.sw.toRadixString(16)}',
      );
    }

    // READ BINARY
    final data = <int>[];
    int offset = 0;
    while (true) {
      final readResp = await apduTag.sendCommandRaw(
        sm.protectCommand(
          Uint8List.fromList([
            0x00,
            0xB0,
            (offset >> 8) & 0xFF,
            offset & 0xFF,
            0xE0,
          ]),
        ),
      );
      final r = sm._unwrapResponse(readResp);
      if (r.sw == 0x9000 || r.sw == 0x6282) {
        data.addAll(r.data);
        if (r.sw == 0x6282 || r.data.length < 0xE0) {
          break;
        }
        offset += r.data.length;
      } else {
        throw Exception(
          'READ BINARY DG ${fid.toRadixString(16)} @$offset: SW=${r.sw.toRadixString(16)}',
        );
      }
    }
    return Uint8List.fromList(data);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DG1 Parser — MRZ TD1 (ICAO 9303 Part 10 §4)
// ─────────────────────────────────────────────────────────────────────────────

class CieDg1Parser {
  static void parse(Uint8List dg1, CieSession session) {
    // DG1 → 61 → 5F1F
    final mrzBytes = _TlvHelper.findNested(dg1, [
      [0x61],
      [0x5F, 0x1F],
    ]);
    if (mrzBytes == null) {
      _debugLog('DG1: 5F1F non trovato');
      return;
    }

    final mrz = String.fromCharCodes(
      mrzBytes,
    ).replaceAll('\n', '').replaceAll('\r', '');
    if (mrz.length < 90) {
      _debugLog('DG1: MRZ troppo corta (${mrz.length})');
      return;
    }

    // TD1 — 3 righe da 30 caratteri
    // Riga 1: [0..1] tipo | [2..4] paese | [5..13] num.doc | [14] check | [15..29] opz.
    // Riga 2: [0..5] DOB | [6] check | [7] sesso | [8..13] scad. | [14] check |
    //         [15..17] naz. | [18..28] opz. | [29] check-composito
    // Riga 3: [0..29] cognome<<nome
    final line1 = mrz.substring(0, 30);
    final line2 = mrz.substring(30, 60);
    final line3 = mrz.substring(60, 90);

    session.documentCode = _clean(line1.substring(0, 2));
    session.issuingState = _clean(line1.substring(2, 5));
    session.documentNumber = _clean(line1.substring(5, 14));
    session.dateOfBirth = line2.substring(0, 6);
    session.gender = line2[7] == '<' ? null : line2[7];
    session.dateOfExpiry = line2.substring(8, 14);
    session.nationality = _clean(line2.substring(15, 18));

    final parts = line3.split('<<');
    session.lastName = _mrzName(parts.isNotEmpty ? parts[0] : '');
    session.firstName = _mrzName(parts.length > 1 ? parts[1] : '');

    _debugLog(
      'DG1: ${session.firstName} ${session.lastName} '
      'doc=${session.documentNumber} dob=${session.dateOfBirth}',
    );
  }

  static String? _clean(String raw) {
    final v = raw.replaceAll('<', '').trim();
    return v.isEmpty ? null : v;
  }

  static String? _mrzName(String raw) {
    final v = raw.replaceAll('<', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return v.isEmpty ? null : v;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DG2 Parser — Foto (ICAO 9303 Part 9 / ISO 19794-5)
// ─────────────────────────────────────────────────────────────────────────────

class CieDg2Parser {
  static void parse(Uint8List dg2, CieSession session) {
    // Struttura: 7F61 → 7F60 → 5F2E (biometric data block)
    final bdb = _TlvHelper.findNested(dg2, [
      [0x7F, 0x61],
      [0x7F, 0x60],
      [0x5F, 0x2E],
    ]);

    Uint8List? img = bdb != null ? _extractFromBdb(bdb) : null;

    // Fallback: scan diretto del DG2 grezzo
    img ??= _scanMagic(dg2);

    if (img != null) {
      session.photoFormat = _formatName(img);
      session.photoByteLength = img.length;
      session.photoBase64 = base64Encode(img);
      _debugLog(
        'DG2: immagine ${img.length} byte format=${session.photoFormat}',
      );
    } else {
      _debugLog('DG2: immagine non trovata');
    }
  }

  /// CBEFF ISO 19794-5: header fisso 46 byte, poi immagine.
  static Uint8List? _extractFromBdb(Uint8List bdb) {
    if (bdb.length > 46) {
      final cand = bdb.sublist(46);
      if (_isJpeg(cand) || _isJp2(cand)) return cand;
    }
    return _scanMagic(bdb);
  }

  static Uint8List? _scanMagic(Uint8List data) {
    for (int i = 0; i < data.length - 4; i++) {
      final s = data.sublist(i);
      if (_isJpeg(s) || _isJp2(s)) return s;
    }
    return null;
  }

  // JPEG: FF D8 FF
  static bool _isJpeg(Uint8List d) =>
      d.length >= 3 && d[0] == 0xFF && d[1] == 0xD8 && d[2] == 0xFF;

  // JPEG2000 SOC (FF 4F) oppure ISO box (00 00 00 0C 6A 50 20 20)
  static bool _isJp2(Uint8List d) {
    if (d.length >= 2 && d[0] == 0xFF && d[1] == 0x4F) {
      return true;
    }
    if (d.length >= 8 &&
        d[0] == 0x00 &&
        d[1] == 0x00 &&
        d[2] == 0x00 &&
        d[3] == 0x0C &&
        d[4] == 0x6A &&
        d[5] == 0x50 &&
        d[6] == 0x20 &&
        d[7] == 0x20) {
      return true;
    }
    return false;
  }

  static String? _formatName(Uint8List d) {
    if (_isJpeg(d)) return 'JPEG';
    if (_isJp2(d)) return 'JPEG2000';
    return null;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DG11 Parser — Additional Personal Details (ICAO 9303 Part 10 A.5)
// CIE: 5F0E nome, 5F2B data nascita, 5F11 luogo nascita,
//      5F42 indirizzo (Via<Comune<Prov), 5F10 codice fiscale
// ─────────────────────────────────────────────────────────────────────────────

class CieDg11Parser {
  static void parse(Uint8List dg11, CieSession session) {
    // Root tag 6B — se non trovato lavora sul grezzo
    final body = _TlvHelper.findTag(dg11, [0x6B]) ?? dg11;

    // ── 5F0E: Nome completo COGNOME<<NOME ─────────────────────────────────
    final nameRaw = _str(_TlvHelper.findTag(body, [0x5F, 0x0E]));
    if (nameRaw != null) {
      session.fullName = nameRaw;
      final parts = nameRaw.split('<<');
      session.fullLastName = _name(parts.isNotEmpty ? parts[0] : '');
      session.fullFirstName = _name(parts.length > 1 ? parts[1] : '');
    }

    // ── 5F2B: Data nascita completa CCYYMMDD ──────────────────────────────
    session.fullDateOfBirth = _field(_TlvHelper.findTag(body, [0x5F, 0x2B]));

    // ── 5F11: Luogo di nascita ────────────────────────────────────────────
    session.placeOfBirth = _field(_TlvHelper.findTag(body, [0x5F, 0x11]));

    // ── 5F42: Indirizzo Via<Comune<Provincia ──────────────────────────────
    final addrRaw = _str(_TlvHelper.findTag(body, [0x5F, 0x42]));
    if (addrRaw != null) {
      session.address = addrRaw
          .replaceAll('<', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    // ── 5F10: Codice fiscale (personal number) ────────────────────────────
    session.taxCode = _field(_TlvHelper.findTag(body, [0x5F, 0x10]));

    _debugLog(
      'DG11: cf=${session.taxCode} dob=${session.fullDateOfBirth} '
      'pob=${session.placeOfBirth} addr=${session.address}',
    );
  }

  static String? _str(Uint8List? b) =>
      b == null ? null : String.fromCharCodes(b);

  static String? _field(Uint8List? b) {
    if (b == null) return null;
    final v = String.fromCharCodes(b).replaceAll('<', '').trim();
    return v.isEmpty ? null : v;
  }

  static String? _name(String raw) {
    final v = raw.replaceAll('<', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return v.isEmpty ? null : v;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TLV helper
// ─────────────────────────────────────────────────────────────────────────────

class _TlvHelper {
  static Uint8List? findTag(Uint8List data, List<int> tag) {
    int o = 0;
    while (o < data.length) {
      final ts = o;
      if ((data[o] & 0x1F) == 0x1F) {
        o++;
        while (o < data.length && (data[o] & 0x80) != 0) {
          o++;
        }
        if (o >= data.length) {
          break;
        }
        o++;
      } else {
        o++;
      }
      final foundTag = data.sublist(ts, o);

      if (o >= data.length) {
        break;
      }
      int len;
      if (data[o] < 0x80) {
        len = data[o++];
      } else {
        final nb = data[o++] & 0x7F;
        if (nb == 0 || o + nb > data.length) {
          break;
        }
        len = 0;
        for (int i = 0; i < nb; i++) {
          len = (len << 8) | data[o++];
        }
      }
      final end = o + len;
      if (end > data.length) {
        break;
      }
      final val = data.sublist(o, end);
      o = end;

      if (_eq(foundTag, tag)) {
        return val;
      }
    }
    return null;
  }

  static Uint8List? findNested(Uint8List data, List<List<int>> path) {
    Uint8List? cur = data;
    for (final t in path) {
      if (cur == null) {
        return null;
      }
      cur = findTag(cur, t);
    }
    return cur;
  }

  static bool _eq(List<int> a, List<int> b) {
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

// ─────────────────────────────────────────────────────────────────────────────
// SmSession — Secure Messaging 3DES
// ─────────────────────────────────────────────────────────────────────────────

class SmSession {
  final Uint8List ksEnc;
  final Uint8List ksMac;
  final Uint8List ssc;

  SmSession({required this.ksEnc, required this.ksMac, required this.ssc});

  Uint8List protectCommand(Uint8List cmd) {
    _incrementSsc();
    final cla = cmd[0];
    final ins = cmd[1];
    final p1 = cmd[2];
    final p2 = cmd[3];

    Uint8List? cmdData;
    int? le;
    if (cmd.length == 4) {
    } else if (cmd.length == 5) {
      le = cmd[4];
    } else {
      final lc = cmd[4];
      cmdData = cmd.sublist(5, 5 + lc);
      if (cmd.length == 5 + lc + 1) le = cmd[5 + lc];
    }

    final smCla = (cla & 0xF8) | 0x0C;
    final header = Uint8List.fromList([smCla, ins, p1, p2]);

    final List<int> do87;
    if (cmdData != null && cmdData.isNotEmpty) {
      final enc = _enc(ksEnc, Uint8List(8), _pad(cmdData));
      do87 = [0x87, enc.length + 1, 0x01, ...enc];
    } else {
      do87 = [];
    }
    final List<int> do97 = le != null ? [0x97, 0x01, le] : [];

    final mac = _mac(
      ksMac,
      _pad(Uint8List.fromList([...ssc, ..._pad(header), ...do87, ...do97])),
    );
    final do8e = [0x8E, 0x08, ...mac];
    final body = [...do87, ...do97, ...do8e];
    return Uint8List.fromList([...header, body.length, ...body, 0x00]);
  }

  SmResponse _unwrapResponse(_ApduResponse resp) {
    _incrementSsc();
    final outerSw = (resp.statusWord1 << 8) | resp.statusWord2;
    if (outerSw != 0x9000 && outerSw != 0x6282) {
      throw Exception('SM response: SW=${outerSw.toRadixString(16)}');
    }

    List<int> rawDo87 = [], rawDo99 = [], rxMac = [];
    int o = 0;
    final pl = resp.payload;
    while (o < pl.length) {
      final tag = pl[o++];
      if (o >= pl.length) {
        break;
      }
      int len;
      if (pl[o] < 0x80) {
        len = pl[o++];
      } else {
        final nb = pl[o++] & 0x7F;
        len = 0;
        for (int i = 0; i < nb; i++) {
          len = (len << 8) | pl[o++];
        }
      }
      if (o + len > pl.length) {
        break;
      }
      final val = pl.sublist(o, o + len);
      o += len;
      if (tag == 0x87) {
        rawDo87 = List.from(val);
      } else if (tag == 0x99) {
        rawDo99 = List.from(val);
      } else if (tag == 0x8E) {
        rxMac = List.from(val);
      }
    }

    final d87 = rawDo87.isNotEmpty
        ? [0x87, ..._encodeLength(rawDo87.length), ...rawDo87]
        : <int>[];
    final d99 = rawDo99.isNotEmpty
        ? [0x99, ..._encodeLength(rawDo99.length), ...rawDo99]
        : <int>[];
    final expMac = _mac(
      ksMac,
      _pad(Uint8List.fromList([...ssc, ...d87, ...d99])),
    );
    if (!_eq(expMac, rxMac)) {
      throw Exception('SM: MAC risposta non valido');
    }

    Uint8List dec = Uint8List(0);
    if (rawDo87.isNotEmpty) {
      dec = _unpad(
        _dec(ksEnc, Uint8List(8), Uint8List.fromList(rawDo87.sublist(1))),
      );
    }
    final sw = rawDo99.length == 2 ? (rawDo99[0] << 8) | rawDo99[1] : outerSw;
    return SmResponse(data: dec, sw: sw);
  }

  void _incrementSsc() {
    for (int i = ssc.length - 1; i >= 0; i--) {
      ssc[i] = (ssc[i] + 1) & 0xFF;
      if (ssc[i] != 0) {
        break;
      }
    }
  }

  Uint8List _enc(Uint8List k, Uint8List iv, Uint8List d) {
    final c = CBCBlockCipher(DESedeEngine())
      ..init(true, ParametersWithIV(KeyParameter(_k24(k)), iv));
    final o = Uint8List(d.length);
    for (int i = 0; i < d.length; i += 8) {
      c.processBlock(d, i, o, i);
    }
    return o;
  }

  Uint8List _dec(Uint8List k, Uint8List iv, Uint8List d) {
    final c = CBCBlockCipher(DESedeEngine())
      ..init(false, ParametersWithIV(KeyParameter(_k24(k)), iv));
    final o = Uint8List(d.length);
    for (int i = 0; i < d.length; i += 8) {
      c.processBlock(d, i, o, i);
    }
    return o;
  }

  Uint8List _mac(Uint8List key, Uint8List pd) {
    final k1 = key.sublist(0, 8), k2 = key.sublist(8, 16);
    final d1 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    final d2 = _SingleDesEngine()..init(false, Uint8List.fromList(k2));
    final d3 = _SingleDesEngine()..init(true, Uint8List.fromList(k1));
    var blk = Uint8List(8);
    for (int i = 0; i < pd.length; i += 8) {
      final x = Uint8List(8);
      for (int j = 0; j < 8; j++) {
        x[j] = pd[i + j] ^ blk[j];
      }
      d1.processBlock(x, 0, blk, 0);
    }
    final tmp = Uint8List(8);
    d2.processBlock(blk, 0, tmp, 0);
    final mac = Uint8List(8);
    d3.processBlock(tmp, 0, mac, 0);
    return mac;
  }

  Uint8List _pad(Uint8List d) {
    final n = 8 - (d.length % 8);
    final o = Uint8List(d.length + n);
    o.setAll(0, d);
    o[d.length] = 0x80;
    return o;
  }

  Uint8List _unpad(Uint8List d) {
    for (int i = d.length - 1; i >= 0; i--) {
      if (d[i] == 0x80) {
        return d.sublist(0, i);
      }
      if (d[i] != 0x00) {
        break;
      }
    }
    return d;
  }

  Uint8List _k24(Uint8List k) => Uint8List.fromList([...k, ...k.sublist(0, 8)]);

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

  bool _eq(List<int> a, List<int> b) {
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

// ─────────────────────────────────────────────────────────────────────────────
// Modelli interni
// ─────────────────────────────────────────────────────────────────────────────

class SmResponse {
  final Uint8List data;
  final int sw;
  const SmResponse({required this.data, required this.sw});
}

class _MrtdApduTransceiverAdapter implements MrtdApduTransceiver {
  final _ApduTag _tag;
  _MrtdApduTransceiverAdapter(this._tag);
  @override
  Future<Uint8List> transceive(Uint8List command) async {
    final r = await _tag.sendCommandRaw(command);
    return Uint8List.fromList([...r.payload, r.statusWord1, r.statusWord2]);
  }
}

abstract class _ApduTag {
  Future<_ApduResponse> sendCommandRaw(Uint8List data);
  static _ApduTag? from(NfcTag tag) {
    final iso7816 = Iso7816.from(tag);
    if (iso7816 != null) {
      return _Iso7816Tag(iso7816);
    }
    final isoDep = IsoDep.from(tag);
    if (isoDep != null) {
      return _IsoDepTag(isoDep);
    }
    return null;
  }
}

class _IsoDepTag implements _ApduTag {
  final IsoDep _dep;
  _IsoDepTag(this._dep);
  @override
  Future<_ApduResponse> sendCommandRaw(Uint8List data) async {
    final r = await _dep.transceive(data: data);
    if (r.length < 2) {
      throw Exception('APDU risposta < 2 byte');
    }
    return _ApduResponse(
      payload: Uint8List.sublistView(r, 0, r.length - 2),
      statusWord1: r[r.length - 2],
      statusWord2: r[r.length - 1],
    );
  }
}

class _Iso7816Tag implements _ApduTag {
  final Iso7816 _iso;
  _Iso7816Tag(this._iso);
  @override
  Future<_ApduResponse> sendCommandRaw(Uint8List data) async {
    final r = await _iso.sendCommandRaw(data);
    return _ApduResponse(
      payload: r.payload,
      statusWord1: r.statusWord1,
      statusWord2: r.statusWord2,
    );
  }
}

class _ApduResponse {
  final Uint8List payload;
  final int statusWord1;
  final int statusWord2;
  const _ApduResponse({
    required this.payload,
    required this.statusWord1,
    required this.statusWord2,
  });
}

class _SingleDesEngine extends DesBase {
  late List<int> _workingKey;
  void init(bool forEncryption, Uint8List key) {
    if (key.length != 8) throw ArgumentError('DES key must be 8 bytes');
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
