import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class MrzCameraScanner extends StatefulWidget {
  final ValueChanged<String> onDetectedText;
  final Color indicatorColor;
  final bool enabled;

  const MrzCameraScanner({
    super.key,
    required this.onDetectedText,
    required this.indicatorColor,
    this.enabled = true,
  });

  @override
  State<MrzCameraScanner> createState() => _MrzCameraScannerState();
}

class _MrzCameraScannerState extends State<MrzCameraScanner> {
  static const _scanInterval = Duration(milliseconds: 1400);

  final TextRecognizer _textRecognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );

  CameraController? _controller;
  Timer? _scanTimer;
  bool _isProcessing = false;
  bool _disposed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  @override
  void didUpdateWidget(covariant MrzCameraScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled == widget.enabled) return;

    if (widget.enabled) {
      _startScanning();
    } else {
      _stopScanning();
    }
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (_disposed || cameras.isEmpty) {
        if (mounted && cameras.isEmpty) {
          setState(() => _error = 'Fotocamera non disponibile');
        }
        return;
      }

      final camera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
      );

      await controller.initialize();
      if (_disposed || !mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _error = null;
      });
      _startScanning();
    } catch (error) {
      if (!mounted || _disposed) return;
      setState(() => _error = 'Fotocamera non disponibile');
      if (kDebugMode) {
        debugPrint('MRZ camera init error: $error');
      }
    }
  }

  void _startScanning() {
    if (!widget.enabled || _disposed) return;
    _scanTimer?.cancel();
    _scanTimer = Timer.periodic(_scanInterval, (_) => _scanFrame());
    unawaited(_scanFrame());
  }

  void _stopScanning() {
    _scanTimer?.cancel();
    _scanTimer = null;
  }

  Future<void> _scanFrame() async {
    if (_disposed || !mounted || !widget.enabled || _isProcessing) return;

    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    _isProcessing = true;
    XFile? picture;
    try {
      picture = await controller.takePicture();
      if (_disposed || !mounted) return;

      final image = InputImage.fromFilePath(picture.path);
      final recognizedText = await _textRecognizer.processImage(image);
      if (_disposed || !mounted) return;

      final rawText = recognizedText.text.trim();
      if (rawText.isEmpty) return;

      widget.onDetectedText(rawText);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('MRZ camera scan error: $error');
      }
    } finally {
      final path = picture?.path;
      if (path != null) {
        unawaited(File(path).delete().catchError((_) => File(path)));
      }
      _isProcessing = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopScanning();
    unawaited(_controller?.dispose());
    _textRecognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final previewSize = controller.value.previewSize;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (previewSize == null)
          CameraPreview(controller)
        else
          FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: previewSize.height,
              height: previewSize.width,
              child: CameraPreview(controller),
            ),
          ),
        CustomPaint(
          painter: _MrzGuidePainter(indicatorColor: widget.indicatorColor),
        ),
      ],
    );
  }
}

class _MrzGuidePainter extends CustomPainter {
  final Color indicatorColor;

  const _MrzGuidePainter({required this.indicatorColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.36)
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = indicatorColor
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;

    final guideRect = Rect.fromLTWH(
      size.width * 0.06,
      size.height * 0.62,
      size.width * 0.88,
      size.height * 0.20,
    );
    final guideRRect = RRect.fromRectAndRadius(
      guideRect,
      const Radius.circular(8),
    );

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, paint);
    canvas.drawRRect(guideRRect, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
    canvas.drawRRect(guideRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _MrzGuidePainter oldDelegate) {
    return oldDelegate.indicatorColor != indicatorColor;
  }
}
