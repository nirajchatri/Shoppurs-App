import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Full-frame camera scanner for barcode / QR (faster detection, no small cutout).
class QrBarcodeScannerPage extends StatefulWidget {
  final void Function(String) onScanned;
  final String title;
  const QrBarcodeScannerPage({
    Key? key,
    required this.onScanned,
    this.title = 'Scan Barcode',
  }) : super(key: key);

  @override
  State<QrBarcodeScannerPage> createState() => _QrBarcodeScannerPageState();
}

class _QrBarcodeScannerPageState extends State<QrBarcodeScannerPage> {
  late final MobileScannerController controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.unrestricted,
    facing: CameraFacing.back,
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.dataMatrix,
    ],
  );
  bool isProcessing = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.title,
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: ValueListenableBuilder(
              valueListenable: controller.torchState,
              builder: (context, state, child) {
                return Icon(
                  state == TorchState.on ? Icons.flash_on : Icons.flash_off,
                  color: state == TorchState.on ? Colors.yellow : Colors.white,
                );
              },
            ),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: controller,
            fit: BoxFit.cover,
            onDetect: (capture) {
              if (isProcessing) return;
              final barcodes = capture.barcodes;
              if (barcodes.isEmpty) return;
              final code = barcodes.first.rawValue;
              if (code == null || code.isEmpty) return;

              setState(() => isProcessing = true);
              widget.onScanned(code);
              if (!mounted) return;
              Navigator.of(context).pop();
            },
          ),
          // Light corner guides only — full camera remains active
          const IgnorePointer(child: _FullFrameScanGuides()),
          Positioned(
            left: 16,
            right: 16,
            bottom: 48,
            child: Text(
              isProcessing
                  ? 'Processing...'
                  : 'Point the camera at a barcode or QR code',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isProcessing ? Colors.yellow : Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w500,
                shadows: const [
                  Shadow(color: Colors.black54, blurRadius: 6),
                ],
              ),
            ),
          ),
          if (isProcessing)
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
        ],
      ),
    );
  }
}

class _FullFrameScanGuides extends StatelessWidget {
  const _FullFrameScanGuides();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _CornerGuidesPainter(),
      child: const SizedBox.expand(),
    );
  }
}

class _CornerGuidesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF9B1B1B)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const inset = 24.0;
    const len = 36.0;
    const left = inset;
    const top = inset + 40;
    final right = size.width - inset;
    final bottom = size.height - inset - 80;

    // Top-left
    canvas.drawLine(const Offset(left, top), const Offset(left + len, top), paint);
    canvas.drawLine(const Offset(left, top), const Offset(left, top + len), paint);
    // Top-right
    canvas.drawLine(Offset(right, top), Offset(right - len, top), paint);
    canvas.drawLine(Offset(right, top), Offset(right, top + len), paint);
    // Bottom-left
    canvas.drawLine(Offset(left, bottom), Offset(left + len, bottom), paint);
    canvas.drawLine(Offset(left, bottom), Offset(left, bottom - len), paint);
    // Bottom-right
    canvas.drawLine(Offset(right, bottom), Offset(right - len, bottom), paint);
    canvas.drawLine(Offset(right, bottom), Offset(right, bottom - len), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
