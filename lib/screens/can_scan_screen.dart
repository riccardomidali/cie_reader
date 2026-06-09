// lib/screens/can_scan_screen.dart
import 'package:camera/camera.dart';
import 'package:cie_reader/screens/nfc_scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../main.dart';
import '../models/cie_session.dart';

class CanScanScreen extends StatefulWidget {
  final bool readPhotoDataGroup;

  const CanScanScreen({super.key, this.readPhotoDataGroup = false});

  @override
  State<CanScanScreen> createState() => _CanScanScreenState();
}

class _CanScanScreenState extends State<CanScanScreen>
    with WidgetsBindingObserver, RouteAware {
  CameraController? _controller;
  int _cameraOpId = 0;
  bool _routeObserverSubscribed = false;
  bool _isRouteVisible = false;
  AppLifecycleState _appLifecycleState = AppLifecycleState.resumed;
  bool _processing = false;
  bool _processed = false;
  String _hint =
      'Inquadra il fronte della CIE e centra il CAN in basso a destra';

  void _resetScanState() {
    if (!mounted) return;
    setState(() {
      _processing = false;
      _processed = false;
      _hint = 'Inquadra il fronte della CIE e centra il CAN in basso a destra';
    });
  }

  Future<void> _disposeController({
    bool invalidatePendingInit = false,
    bool notify = true,
  }) async {
    if (invalidatePendingInit) {
      _cameraOpId++;
    }
    final controller = _controller;
    _controller = null;
    if (notify && mounted && controller != null) {
      setState(() {});
    }
    if (controller != null) {
      await controller.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeObserverSubscribed) return;

    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
      _routeObserverSubscribed = true;
      _isRouteVisible = route.isCurrent;
      _syncCameraLifecycle();
    }
  }

  @override
  void dispose() {
    if (_routeObserverSubscribed) {
      routeObserver.unsubscribe(this);
    }
    WidgetsBinding.instance.removeObserver(this);
    _disposeController(invalidatePendingInit: true, notify: false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appLifecycleState = state;
    _syncCameraLifecycle();
  }

  Future<void> _initCamera() async {
    if (_controller != null && _controller!.value.isInitialized) {
      return;
    }

    final opId = ++_cameraOpId;
    await _disposeController();
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted || opId != _cameraOpId) return;

    final cameras = await availableCameras();
    if (!mounted || opId != _cameraOpId || cameras.isEmpty) return;

    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      back,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    await controller.initialize();
    if (!mounted || opId != _cameraOpId) {
      await controller.dispose();
      return;
    }

    setState(() {
      _controller = controller;
    });
    _resetScanState();
  }

  void _syncCameraLifecycle() {
    final shouldRunCamera =
        _isRouteVisible && _appLifecycleState == AppLifecycleState.resumed;
    if (shouldRunCamera) {
      _initCamera();
    } else {
      _disposeController(invalidatePendingInit: true);
    }
  }

  @override
  void didPush() {
    _isRouteVisible = true;
    _syncCameraLifecycle();
  }

  @override
  void didPopNext() {
    _isRouteVisible = true;
    _syncCameraLifecycle();
  }

  @override
  void didPushNext() {
    _isRouteVisible = false;
    _syncCameraLifecycle();
  }

  @override
  void didPop() {
    _isRouteVisible = false;
    _syncCameraLifecycle();
  }

  // ─── Scatto + OCR ────────────────────────────────────────────────────────

  Future<void> _captureAndScan() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _processing ||
        _processed) {
      return;
    }

    setState(() {
      _processing = true;
      _hint = 'Analisi in corso...';
    });

    try {
      final file = await _controller!.takePicture();
      final result = await _runOcr(file.path);
      final rawText = result.text;

      debugPrint('OCR raw: ${rawText.replaceAll('\n', '|')}');
      await _onRecognizedText(result);

      if (!_processed) {
        setState(() {
          _hint = 'CAN non trovato, riprova avvicinando il fronte della carta';
          _processing = false;
        });
      }
    } catch (e) {
      debugPrint('Errore scatto: $e');
      setState(() {
        _hint = 'Errore, riprova';
        _processing = false;
      });
    }
  }

  Future<RecognizedText> _runOcr(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return await recognizer.processImage(inputImage);
    } finally {
      recognizer.close();
    }
  }

  // ─── Estrazione CAN ─────────────────────────────────────────────────────

  String _compactOcrText(String value) {
    return value.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  String _normalizeDigitLikeChar(String char) {
    switch (char) {
      case 'O':
      case 'Q':
      case 'D':
        return '0';
      case 'I':
      case 'L':
        return '1';
      case 'Z':
        return '2';
      case 'S':
        return '5';
      case 'G':
        return '6';
      case 'B':
        return '8';
      default:
        return char;
    }
  }

  String? _normalizeCanCandidate(String rawCandidate) {
    final compact = _compactOcrText(rawCandidate);
    if (compact.length != 6) return null;

    if (RegExp(r'^\d{6}$').hasMatch(compact)) {
      return compact;
    }

    final digitLikeCount = compact
        .split('')
        .where((char) => RegExp(r'[0-9OQDILSZGB]').hasMatch(char))
        .length;
    if (digitLikeCount < 5) {
      return null;
    }

    final normalized = compact.split('').map(_normalizeDigitLikeChar).join();
    return RegExp(r'^\d{6}$').hasMatch(normalized) ? normalized : null;
  }

  Iterable<String> _candidateSnippetsFromLine(String line) sync* {
    final compactLine = _compactOcrText(line);
    if (compactLine.isEmpty) return;

    final explicitCanMatches = RegExp(
      r'CAN([A-Z0-9]{6,8})',
    ).allMatches(compactLine);
    for (final match in explicitCanMatches) {
      yield match.group(1)!;
    }

    for (final token in line.toUpperCase().split(RegExp(r'[^A-Z0-9]+'))) {
      if (token.isNotEmpty) {
        yield token;
      }
    }

    final digitLikeMatches = RegExp(
      r'[0-9OQDILSZGB]{6}',
    ).allMatches(compactLine);
    for (final match in digitLikeMatches) {
      yield match.group(0)!;
    }
  }

  String? _extractCanFromRecognizedText(RecognizedText recognizedText) {
    final lineEntries = <_OcrLineEntry>[];
    for (final block in recognizedText.blocks) {
      for (final line in block.lines) {
        final text = line.text.trim();
        if (text.isNotEmpty) {
          lineEntries.add(
            _OcrLineEntry(text: text, boundingBox: line.boundingBox),
          );
        }
      }
    }

    if (lineEntries.isEmpty) {
      final rawLines = recognizedText.text
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty);
      lineEntries.addAll(rawLines.map((line) => _OcrLineEntry(text: line)));
    }

    final maxBottom = lineEntries.fold<double>(
      0,
      (value, entry) => entry.boundingBox == null
          ? value
          : value > entry.boundingBox!.bottom
          ? value
          : entry.boundingBox!.bottom,
    );
    final maxRight = lineEntries.fold<double>(
      0,
      (value, entry) => entry.boundingBox == null
          ? value
          : value > entry.boundingBox!.right
          ? value
          : entry.boundingBox!.right,
    );

    _CanCandidate? bestCandidate;
    for (int index = 0; index < lineEntries.length; index++) {
      final entry = lineEntries[index];
      final compactLine = _compactOcrText(entry.text);
      final containsCanLabel = compactLine.contains('CAN');
      final bottomBonus = entry.boundingBox != null && maxBottom > 0
          ? ((entry.boundingBox!.bottom / maxBottom) * 120).round()
          : index * 10;
      final rightBonus = entry.boundingBox != null && maxRight > 0
          ? ((entry.boundingBox!.right / maxRight) * 60).round()
          : 0;
      final lineBonus = bottomBonus + rightBonus + (containsCanLabel ? 180 : 0);

      for (final snippet in _candidateSnippetsFromLine(entry.text)) {
        final normalized = _normalizeCanCandidate(snippet);
        if (normalized == null) continue;

        final compactSnippet = _compactOcrText(snippet);
        final exactDigits = RegExp(r'^\d{6}$').hasMatch(compactSnippet);
        final score =
            (exactDigits ? 1000 : 850) +
            lineBonus +
            (compactLine.endsWith(compactSnippet) ? 50 : 0) +
            (compactSnippet == normalized ? 25 : 0);

        final candidate = _CanCandidate(
          value: normalized,
          score: score,
          source: snippet,
          line: entry.text,
        );
        if (bestCandidate == null || candidate.score > bestCandidate.score) {
          bestCandidate = candidate;
        }
      }
    }

    if (bestCandidate != null) {
      debugPrint(
        'CAN candidato scelto: ${bestCandidate.value} '
        '(source=${bestCandidate.source}, score=${bestCandidate.score}, line=${bestCandidate.line})',
      );
    }

    return bestCandidate?.value;
  }

  Future<void> _onRecognizedText(RecognizedText recognizedText) async {
    if (_processed) return;

    final can = _extractCanFromRecognizedText(recognizedText);
    debugPrint('CAN estratto: $can');

    if (can == null) {
      setState(() {
        _hint = 'CAN non trovato, riprova';
      });
      return;
    }

    _processed = true;

    setState(() {
      _hint = 'CAN rilevato, avvio lettura NFC...';
    });

    final session = CieSession(can: can);

    await _disposeController();
    if (!mounted) return;

    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;

    //Navigator.pushNamed(context, '/nfc_scan', arguments: session);
    final retryRequested = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (context) => NfcScanScreen(
          session: session,
          readPhotoDataGroup: widget.readPhotoDataGroup,
        ),
      ),
    );
    if (!mounted) return;

    if (retryRequested == true) {
      _resetScanState();
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      _syncCameraLifecycle();
    }
  }

  // ─── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scansiona il fronte della CIE'),
        backgroundColor: Colors.blue.shade800,
        foregroundColor: Colors.white,
      ),
      body: _controller != null && _controller!.value.isInitialized
          ? Stack(
              children: [
                ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _controller!.value.previewSize!.height,
                        height: _controller!.value.previewSize!.width,
                        child: CameraPreview(_controller!),
                      ),
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _CanOverlayPainter(),
                  child: const SizedBox.expand(),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 120),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _hint,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 40),
                    child: GestureDetector(
                      onTap: _captureAndScan,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _processing ? Colors.grey : Colors.white,
                          border: Border.all(
                            color: Colors.blue.shade800,
                            width: 4,
                          ),
                        ),
                        child: _processing
                            ? const Padding(
                                padding: EdgeInsets.all(20),
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                ),
                              )
                            : const Icon(
                                Icons.camera_alt,
                                size: 32,
                                color: Colors.blue,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

class _CanCandidate {
  final String value;
  final int score;
  final String source;
  final String line;

  const _CanCandidate({
    required this.value,
    required this.score,
    required this.source,
    required this.line,
  });
}

class _OcrLineEntry {
  final String text;
  final Rect? boundingBox;

  const _OcrLineEntry({required this.text, this.boundingBox});
}

// ─── Overlay ─────────────────────────────────────────────────────────────────

class _CanOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rectWidth = size.width * 0.34;
    final rectHeight = size.height * 0.08;
    final rectLeft = size.width * 0.56;
    final rectTop = size.height * 0.62;
    final canRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(rectLeft, rectTop, rectWidth, rectHeight),
      const Radius.circular(8),
    );

    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(canRect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      canRect,
      Paint()
        ..color = Colors.blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_) => false;
}
