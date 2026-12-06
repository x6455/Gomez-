import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telebirrbybr7/screens/bank_amount_page.dart';
import 'package:telebirrbybr7/services/permission_consent.dart';
import 'package:telebirrbybr7/services/scan_account_storage.dart';

class QRScannerScreen extends StatefulWidget {
  const QRScannerScreen({super.key});

  @override
  State<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends State<QRScannerScreen> {
  MobileScannerController controller = MobileScannerController();
  bool hasPermission = false;
  bool isProcessing = false;
  bool cameraConsentMissing = false;
  bool cameraPermissionPermanentlyDenied = false;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  // Request camera access on first launch
  Future<void> _checkPermission() async {
    // BEGIN: consent-gated QR camera permission
    if (!await PermissionConsentStore.hasCameraConsent()) {
      if (mounted) {
        setState(() {
          cameraConsentMissing = true;
          hasPermission = false;
        });
      }
      return;
    }

    var status = await Permission.camera.status;
    if (!status.isGranted) {
      status = await Permission.camera.request();
    }
    if (!mounted) return;
    setState(() {
      hasPermission = status.isGranted;
      cameraPermissionPermanentlyDenied = status.isPermanentlyDenied;
    });
    // END: consent-gated QR camera permission
  }

  // THE MAIN FLOW: Scan -> Wait 4s -> Fetch Saved Data -> Navigate
  Future<void> _processScan() async {
    if (isProcessing) return;

    setState(() {
      isProcessing = true;
    });

    // 1. Wait for 4 seconds as requested
    await Future.delayed(const Duration(seconds: 4));

    // 2. Access the active account saved from the Apps Page
    final account = await ScanAccountStorage.loadActive();

    if (!mounted) return;
    if (account == null) {
      setState(() => isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Save a scan-pay account and set it active first"),
        ),
      );
      return;
    }

    // 3. Proceed to BankAmountPage with the saved data and flag active
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => BankAmountPage(
          accountName: account.name,
          accountNumber: account.number,
          bankName: account.bankName,
          isFromQr: true, // <-- Added parameter to trigger custom receipt flow
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!hasPermission) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Camera access is needed to scan a QR code.',
                  style: TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                if (cameraConsentMissing)
                  const Text(
                    'Return to Home and choose Camera under Privacy and permissions.',
                    style: TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center,
                  )
                else
                  TextButton(
                    onPressed: cameraPermissionPermanentlyDenied
                        ? openAppSettings
                        : _checkPermission,
                    child: Text(
                      cameraPermissionPermanentlyDenied
                          ? 'Open Android Settings'
                          : 'Try again',
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Camera View
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              _processScan();
            },
          ),

          // 2. Dimmable Overlay with Cutout (Matching your screenshot)
          ColorFiltered(
            colorFilter: ColorFilter.mode(
              Colors.black.withValues(alpha: 0.5),
              BlendMode.srcOut,
            ),
            child: Stack(
              children: [
                Container(color: Colors.black),
                Center(
                  child: Container(
                    width: 260,
                    height: 260,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. UI Elements (Brackets, Text, and Buttons)
          SafeArea(
            child: Column(
              children: [
                // Top Bar
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    padding: const EdgeInsets.all(20),
                    icon: const Icon(Icons.arrow_back,
                        color: Colors.white, size: 30),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),

                const Spacer(),

                // Scanner Frame Brackets
                Center(
                  child: SizedBox(
                    width: 260,
                    height: 260,
                    child: CustomPaint(painter: BracketPainter()),
                  ),
                ),

                const SizedBox(height: 30),

                // Dynamic Status Text
                Text(
                  isProcessing
                      ? "Processing payment details..."
                      : "Align QR code within frame to scan",
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),

                // Loading indicator during the 4-second wait
                if (isProcessing)
                  const Padding(
                    padding: EdgeInsets.only(top: 20),
                    child: CircularProgressIndicator(color: Colors.white),
                  ),

                const Spacer(),

                // Bottom Controls (Light and Gallery)
                Padding(
                  padding: const EdgeInsets.only(bottom: 60),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildBottomAction(Icons.flashlight_on, "Light", () {
                        controller.toggleTorch();
                      }),
                      _buildBottomAction(Icons.image, "Gallery", () {
                        // Gallery logic can go here
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomAction(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: Colors.white, size: 38),
          const SizedBox(height: 8),
          Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
      ),
    );
  }
}

class BracketPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;

    const double l = 25;

    // Top Left
    canvas.drawLine(Offset.zero, const Offset(l, 0), paint);
    canvas.drawLine(Offset.zero, const Offset(0, l), paint);

    // Top Right
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - l, 0), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, l), paint);

    // Bottom Left
    canvas.drawLine(Offset(0, size.height), Offset(0, size.height - l), paint);
    canvas.drawLine(Offset(0, size.height), Offset(l, size.height), paint);

    // Bottom Right
    canvas.drawLine(Offset(size.width, size.height),
        Offset(size.width - l, size.height), paint);
    canvas.drawLine(Offset(size.width, size.height),
        Offset(size.width, size.height - l), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
