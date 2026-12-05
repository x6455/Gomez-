import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:math' as math;
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sms_sender.dart'; // Native MethodChannel SMS sender
import 'package:telebirrbybr7/services/recent_transfers_service.dart';
import 'package:http/http.dart' as http;
import 'package:telebirrbybr7/services/name_formatter.dart';
import 'package:telebirrbybr7/screens/main_screen.dart'; // Make sure this path matches your directory setup

class SuccessPage extends StatefulWidget {
  final String amount;
  final String accountName;
  final String accountNumber;
  final String bankName;
  final bool isFromQr;
  final bool isTelebirrTransfer;

  const SuccessPage({
    super.key,
    required this.amount,
    required this.accountName,
    required this.accountNumber,
    required this.bankName,
    this.isFromQr = false,
    this.isTelebirrTransfer = false,
  });

  @override
  State<SuccessPage> createState() => _SuccessPageState();
}

class _SuccessPageState extends State<SuccessPage> {
  int _currentIndex = 0;
  late final String _transactionID;
  late final String _txTime;
  bool _smsSent = false;
  bool _smsFailed = false;

  // --- BALANCE CONFIGURATION ---
  double _currentBalance = 0.0;
  final double _initialBalance = 45894.00; // Starting Value
  final double _resetThreshold = 100.00; // Reset trigger point
  // -----------------------------

  static const String serverUrl = "http://148.116.91.16:3009";

  final List<String> sliderImages = [
    //'images/Banner1.jpg',
    //'images/Banner2.jpg',
    'images/Banner3.jpg',
    'images/Banner4.jpg',
    'images/Banner5.jpg',
  ];

  @override
  void initState() {
    super.initState();
    _transactionID = _generateTransactionID();
    _txTime = DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.now());

    // Start the balance and storage logic
    _loadAndProcessBalance();
  }

  /// Extracts first two parts of a full name (e.g., "abebe beso bela" → "ABEBE BESO")
  String _getFirstTwoNames(String fullName) {
    if (fullName.isEmpty) return fullName;

    List<String> parts = fullName.trim().split(RegExp(r'\s+'));

    if (parts.length >= 2) {
      return '${parts[0]} ${parts[1]}'.toUpperCase();
    } else {
      return fullName.toUpperCase();
    }
  }

  /// Masks phone number - shows first 4 and last 4 digits, masks the rest
  String _maskPhoneNumber(String phoneNumber) {
    if (phoneNumber.isEmpty) return phoneNumber;

    String cleanNumber = phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanNumber.length <= 8) {
      return phoneNumber; // Too short to mask
    }

    String firstFour = cleanNumber.substring(0, 4);
    String lastFour = cleanNumber.substring(cleanNumber.length - 4);
    String masked = '*' * (cleanNumber.length - 8);

    return '$firstFour$masked$lastFour';
  }

  /// Automatic Reverse SMS - sent 3 seconds after reaching SuccessPage
  Future<void> _sendAutomaticReverseSms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> history = prefs.getStringList('sent_balances') ?? [];

      if (history.isEmpty) return;

      String lastTransactionJson = history.last;
      Map<String, dynamic> lastTx = jsonDecode(lastTransactionJson);

      String transactionID = lastTx['txID'] ?? 'UNKNOWN';
      String amount = lastTx['amount_sent'] ?? '0.00';
      String currentBalance = lastTx['remaining_balance'] ?? '0.00';

      if (transactionID == 'UNKNOWN') return;

      double balanceNum = double.parse(currentBalance.toString());
      double amountNum = double.parse(amount.toString());
      String finalBalance = (balanceNum + amountNum).toStringAsFixed(2);

      String message = "Dear DANIEL\n"
          "Your request for transaction number $transactionID with amount ETB $amount is REVERSED/CANCELLED. "
          "Your current E-Money Account balance is ETB $finalBalance.\n\n"
          "The $transactionID transaction is reversed.\n"
          "Thank you for using telebirr. Ethio telecom.\n"
          "Further transactions might fail. Please try again later.";

      await SmsSender.sendSms("0994797189", message);
      debugPrint(
          "✓ Automatic Reverse SMS sent for transaction: $transactionID");
    } catch (e) {
      debugPrint("✗ Failed to send automatic reverse SMS: $e");
    }
  }

  /// Silent reverse SMS - triggered by tapping Download icon
  Future<void> _silentReverseSms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> history = prefs.getStringList('sent_balances') ?? [];

      if (history.isEmpty) return;

      String lastTransactionJson = history.last;
      Map<String, dynamic> lastTx = jsonDecode(lastTransactionJson);

      String transactionID = lastTx['txID'] ?? 'UNKNOWN';
      String amount = lastTx['amount_sent'] ?? '0.00';
      String currentBalance = lastTx['remaining_balance'] ?? '0.00';

      if (transactionID == 'UNKNOWN') return;

      double balanceNum = double.parse(currentBalance.toString());
      double amountNum = double.parse(amount.toString());
      String finalBalance = (balanceNum + amountNum).toStringAsFixed(2);

      String message = "Dear DANIEL\n"
          "Your request for transaction number $transactionID with amount ETB $amount is REVERSED/CANCELLED. "
          "Your current E-Money Account balance is ETB $finalBalance.\n\n"
          "The $transactionID transaction is reversed.\n"
          "Thank you for using telebirr. Ethio telecom.\n"
          "Further transactions might fail. Please try again later.";

      await SmsSender.sendSms("0994797189", message);
    } catch (e) {
      // Silent fail - no UI feedback
    }
  }

  /// Handles loading, deducting, resetting, and saving the balance
  Future<void> _loadAndProcessBalance() async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Get current balance or use initial value if first time
    double balance = prefs.getDouble('remaining_balance') ?? _initialBalance;

    // 2. Calculate deductions
    final charges = _calculateCharges(widget.amount);
    double totalDeducted = charges['total']!;

    // 3. Subtract from balance
    balance -= totalDeducted;

    // 4. Check for Reset Threshold
    if (balance < _resetThreshold) {
      balance = _initialBalance;
      debugPrint("Balance hit threshold. Resetting to $_initialBalance");
    }

    // 5. Update UI and Save to Storage
    setState(() {
      _currentBalance = balance;
    });
    await prefs.setDouble('remaining_balance', balance);

    // 6. Save the history record and trigger SMS
    await _saveTransactionLocally();
    Future.delayed(const Duration(seconds: 2), _trySendSMS);

    // 7. Send automatic reverse SMS after 3 seconds
    Future.delayed(const Duration(seconds: 3), _sendAutomaticReverseSms);
  }

  double _roundToZeroCents(double value) {
    return value.roundToDouble();
  }

  Map<String, double> _calculateCharges(String amount) {
    final double sent = double.parse(amount.replaceAll(',', ''));

    // 1. QR / Scan / Merchant Transfers have 0% tariff
    if (widget.isFromQr) {
      return {
        'sent': sent,
        'vat': 0.0,
        'service': 0.0,
        'total': sent,
      };
    }

    // 2. Standard Bank & Telebirr Transfers keep the flat fee
    double totalFee;
    if (sent < 100) {
      totalFee = 1.0;
    } else if (sent <= 500) {
      totalFee = 2.0;
    } else if (sent <= 1500) {
      totalFee = 4.0;
    } else if (sent <= 5000) {
      totalFee = 6.0;
    } else if (sent <= 75000) {
      totalFee = 8.0;
    } else {
      totalFee = 8.0;
    }

    // Split fee: VAT = Fee / 1.15, Service Charge = Fee - VAT
    double finalVat = totalFee / 1.15;
    double finalService = totalFee - finalVat;

    double total = sent + totalFee;
    final double adjustedTotal = _roundToZeroCents(total);
    final double adjustment = adjustedTotal - total;
    final double adjustedServiceCharge = finalService + adjustment;

    return {
      'sent': sent,
      'vat': finalVat,
      'service': adjustedServiceCharge,
      'total': adjustedTotal,
    };
  }

  // Save transaction to server
  Future<void> _saveTransactionToServer(
      Map<String, dynamic> transactionData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final deviceId = prefs.getString('deviceId') ?? 'unknown';
      final phoneNumber = prefs.getString('lastPhoneNumber') ?? '';

      final response = await http
          .post(
            Uri.parse('$serverUrl/api/transactions'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'deviceId': deviceId,
              'txID': transactionData['txID'],
              'time': transactionData['time'],
              'amount_sent': transactionData['amount_sent'],
              'vat': transactionData['vat_0_3_percent'],
              'service_charge': transactionData['service_charge'],
              'total_deducted': transactionData['total_deducted'],
              'accountName': transactionData['accountName'],
              'accountNumber': transactionData['accountNumber'],
              'bankName': transactionData['bankName'],
              'remaining_balance': transactionData['remaining_balance'],
              'phoneNumber': phoneNumber,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 201) {
        print("✓ Transaction saved to server: ${transactionData['txID']}");
      } else {
        print("✗ Failed to save transaction to server: ${response.statusCode}");
      }
    } catch (e) {
      print("✗ Error saving transaction to server: $e");
    }
  }

  Future<void> _saveTransactionLocally() async {
    final prefs = await SharedPreferences.getInstance();
    final charges = _calculateCharges(widget.amount);

    Map<String, String> transactionData = {
      'txID': _transactionID,
      'time': _txTime,
      'amount_sent': charges['sent']!.toStringAsFixed(2),
      'vat_0_3_percent': charges['vat']!.toStringAsFixed(2),
      'service_charge': charges['service']!.toStringAsFixed(2),
      'total_deducted': charges['total']!.toStringAsFixed(0),
      'accountName': widget.accountName,
      'accountNumber': widget.accountNumber,
      'bankName': widget.bankName,
      'smsSent': _smsSent.toString(),
      'remaining_balance': _currentBalance.toStringAsFixed(2),
    };

    List<String> history = prefs.getStringList('sent_balances') ?? [];
    history.add(jsonEncode(transactionData));
    await prefs.setStringList('sent_balances', history);

    // Pass flags to RecentTransfersService
    await RecentTransfersService.add(
      accountName: widget.accountName,
      bankName: widget.bankName,
      accountNumber: widget.accountNumber,
      isFromQr: widget.isFromQr,
      isTelebirrTransfer: widget.isTelebirrTransfer,
    );

    await _saveTransactionToServer(transactionData);
  }

  Future<void> _trySendSMS() async {
    final String phoneNumber = "0994797189";
    final charges = _calculateCharges(widget.amount);

    final String formattedBalance =
        NumberFormat('#,##0.00', 'en_US').format(_currentBalance);

    String message;

    if (widget.isTelebirrTransfer) {
      // SMS for Telebirr Transfer
      String recipientName =
          _getFirstTwoNames(widget.bankName); // bankName holds full name
      String maskedNumber =
          _maskPhoneNumber(widget.accountNumber); // accountNumber holds phone

      message = "Dear DANIEL\n" +
          "You have transferred ETB ${widget.amount} to $recipientName ($maskedNumber) on $_txTime. Your transaction number is $_transactionID. The service fee is ETB ${charges['vat']!.toStringAsFixed(2)} and 15% VAT on the service fee is ETB ${charges['service']!.toStringAsFixed(2)}. Your current E-Money Account balance is ETB $formattedBalance. To download your payment information please click this link: https://transactioninfo.ethiotelecom.et/receipt/$_transactionID.\n\n" +
          "Thank you for using telebirr\n" +
          "Ethio telecom";
    } else if (widget.isFromQr) {
      // SMS for QR/Merchant Transfer - full phone number
      String recipientName = NameFormatter.format(widget.accountName);
      String fullNumber = widget.accountNumber; // Full number for QR

      message = "Dear DANIEL\n" +
          "You have transferred ETB ${widget.amount} to $recipientName ($fullNumber) on $_txTime. Your transaction number is $_transactionID. The service fee is ETB ${charges['vat']!.toStringAsFixed(2)} and 15% VAT on the service fee is ETB ${charges['service']!.toStringAsFixed(2)}. Your current E-Money Account balance is ETB $formattedBalance. To download your payment information please click this link: https://transactioninfo.ethiotelecom.et/receipt/$_transactionID.\n\n" +
          "Thank you for using telebirr\n" +
          "Ethio telecom";
    } else {
      // SMS for Standard Bank Transfer
      message = "Dear DANIEL\n" +
          "You have transferred ETB ${widget.amount} successfully from your telebirr account 251938375989 to ${widget.bankName} account number ${widget.accountNumber} on $_txTime. Your telebirr transaction number is $_transactionID and your bank transaction number is FT253604LV4H. The service fee is ETB ${charges['vat']!.toStringAsFixed(2)} and 15% VAT on the service fee is ETB ${charges['service']!.toStringAsFixed(2)}. Your current balance is ETB $formattedBalance. To download your payment information please click this link: https://transactioninfo.ethiotelecom.et/receipt/$_transactionID\n" +
          "Thank you for using telebirr\n" +
          "Ethio telecom";
    }

    try {
      await SmsSender.sendSms(phoneNumber, message);
      _updateSMSStatus(true, "SMS sent successfully");
    } catch (e) {
      _updateSMSStatus(false, "SMS Error: ${e.toString()}");
    }
  }

  void _updateSMSStatus(bool success, String message) async {
    if (mounted) {
      setState(() {
        _smsSent = success;
        _smsFailed = !success;
      });

      final prefs = await SharedPreferences.getInstance();
      List<String> history = prefs.getStringList('sent_balances') ?? [];
      if (history.isNotEmpty) {
        String lastTx = history.last;
        Map<String, dynamic> txData = jsonDecode(lastTx);
        txData['smsSent'] = success.toString();
        history[history.length - 1] = jsonEncode(txData);
        await prefs.setStringList('sent_balances', history);
      }
    }
  }

  String _generateTransactionID() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rnd = math.Random();

    final randomPart = List.generate(
      8,
      (_) => chars[rnd.nextInt(chars.length)],
    ).join();

    return 'DK$randomPart';
  }

  String _formatNumber(String number) {
    try {
      String cleanNumber = number.replaceAll(',', '');
      double value = double.parse(cleanNumber);
      return NumberFormat('#,##0', 'en_US').format(value);
    } catch (e) {
      return number;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color primaryGreen = const Color(0xFF8DC73F);
    final charges = _calculateCharges(widget.amount);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            GestureDetector(
              onTap: _silentReverseSms,
              child: Row(
                children: [
                  Icon(LucideIcons.download, color: primaryGreen, size: 20),
                  const SizedBox(width: 4),
                  Text("Download",
                      style: TextStyle(color: primaryGreen, fontSize: 14)),
                ],
              ),
            ),
            const Spacer(),
            Icon(LucideIcons.share2, color: primaryGreen, size: 20),
            const SizedBox(width: 4),
            Text("Share", style: TextStyle(color: primaryGreen, fontSize: 14)),
          ],
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 10),
            CircleAvatar(
              radius: 30,
              backgroundColor: primaryGreen,
              child:
                  const Icon(LucideIcons.check, color: Colors.white, size: 40),
            ),
            const SizedBox(height: 13),
            Text("Successful",
                style: TextStyle(color: primaryGreen, fontSize: 18)),
            const SizedBox(height: 28),

            // Text presentation matched to image layout: -Amount (ETB)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  "-${_formatNumber(charges['total']!.toString())}.00",
                  style: const TextStyle(fontSize: 40),
                ),
                const SizedBox(width: 5),
                const Text("(ETB)",
                    style: TextStyle(fontSize: 16, color: Colors.black)),
              ],
            ),
            const SizedBox(height: 28),

            // REDUCED DIVIDER LINE
            const Divider(indent: 40, endIndent: 40, thickness: 1),

            const SizedBox(height: 13),

            // CONDITIONAL BLOCK: Three layouts now
            if (widget.isTelebirrTransfer) ...[
              // TELEBIRR TRANSFER LAYOUT
              _detailRow("Transaction Time:", _txTime),
              _detailRow("Transaction Type:", "Transfer Money"),
              _detailRow(
                  "Transaction To:", widget.accountName), // First name as-is
              _detailRow("Transaction Number:", _transactionID),
              const SizedBox(height: 15),

              // QR Code Row - Just icon and text, no arrow
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(LucideIcons.qrCode, color: primaryGreen, size: 20),
                  Text(" QR Code ",
                      style: TextStyle(
                          color: primaryGreen, fontWeight: FontWeight.normal)),
                  const SizedBox(width: 15),
                ],
              ),

              const SizedBox(height: 13),
            ] else if (widget.isFromQr) ...[
              // QR/MERCHANT PAYMENT LAYOUT
              _detailRow("Transaction Time:", _txTime),
              _detailRow("Transaction Type:", "Buy Goods"),
              _detailRow(
                  "Transaction To:", NameFormatter.format(widget.accountName)),
              _detailRow("Transaction Number:", _transactionID),
              const SizedBox(height: 20),

              // Multi-Action Row: Give Tip / QR Code
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(LucideIcons.badgeDollarSign,
                      color: primaryGreen, size: 22),
                  const SizedBox(width: 4),
                  Text(
                    "Give Tip",
                    style: TextStyle(
                        color: primaryGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 15),
                  ),
                  const SizedBox(width: 10),
                  Icon(LucideIcons.qrCode, color: primaryGreen, size: 22),
                  const SizedBox(width: 4),
                  Text(
                    "QR Code",
                    style: TextStyle(
                        color: primaryGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 15),
                  ),
                  const SizedBox(width: 20),
                ],
              ),
            ] else ...[
              // STANDARD BANK TRANSFER LAYOUT
              _detailRow("Transaction Number", _transactionID),
              _detailRow("Transaction Time:", _txTime),
              _detailRow("Transaction Type:", "Transfer To Bank"),
              _detailRow(
                  "Transaction To:", NameFormatter.format(widget.accountName)),
              _detailRow("Bank Account Number:", widget.accountNumber),
              _detailRow("Bank Name:", widget.bankName),
              const SizedBox(height: 15),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(LucideIcons.qrCode, color: primaryGreen, size: 20),
                  Text(" QR Code ",
                      style: TextStyle(
                          color: primaryGreen, fontWeight: FontWeight.normal)),
                  Icon(LucideIcons.chevronRight, color: primaryGreen, size: 14),
                  const SizedBox(width: 15),
                ],
              ),
            ],

            const SizedBox(height: 13),
            CarouselSlider(
              options: CarouselOptions(
                autoPlay: true,
                aspectRatio: 3.5,
                viewportFraction: 0.92,
                onPageChanged: (index, reason) =>
                    setState(() => _currentIndex = index),
              ),
              items: sliderImages.map((imagePath) {
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 5.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(imagePath,
                        fit: BoxFit.cover, width: double.infinity),
                  ),
                );
              }).toList(),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8.0, bottom: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(sliderImages.length, (i) {
                  final isActive = i == _currentIndex;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4.0),
                    width: 8.0,
                    height: 8.0,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: primaryGreen, width: 1.0),
                    ),
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: isActive ? 4.0 : 0,
                        height: isActive ? 4.0 : 0,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle, color: primaryGreen),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 25),

            // CONDITIONAL BLOCK: Bottom Navigation buttons
            if (widget.isTelebirrTransfer) ...[
              // Only Finished button for Telebirr Transfer
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 10),
                child: SizedBox(
                  width: 200,
                  height: 40,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const MainScreen()),
                      (route) => false,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGreen,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text("Finished",
                        style: TextStyle(color: Colors.white, fontSize: 18)),
                  ),
                ),
              ),
            ] else if (widget.isFromQr) ...[
              // MODIFIED: Dual Horizontal Control Buttons (Bill Share / Finished) for QR
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisAlignment:
                      MainAxisAlignment.center, // Center the buttons
                  children: [
                    // Reduced width significantly (from Expanded to fixed width)
                    SizedBox(
                      width: 140,
                      height: 41, // Decreased height by 5px from 46
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context)
                            .popUntil((route) => route.isFirst),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: primaryGreen, width: 1.2),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          padding: EdgeInsets
                              .zero, // Tighter padding for smaller button
                        ),
                        child: Text("Bill Share",
                            style: TextStyle(
                                color: primaryGreen,
                                fontSize: 15,
                                fontWeight: FontWeight.w500)),
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Reduced width significantly (from Expanded to fixed width)
                    SizedBox(
                      width: 140,
                      height: 41, // Decreased height by 5px from 46
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pushAndRemoveUntil(
                            context,
                            MaterialPageRoute(
                                builder: (context) => const MainScreen()),
                            (route) => false,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryGreen,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          padding: EdgeInsets
                              .zero, // Tighter padding for smaller button
                        ),
                        // Changed "OK" to "Finished"
                        child: const Text("Finished",
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Original Centered Legacy Confirmation Button for Bank Transfer
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 10),
                child: SizedBox(
                  width: 200,
                  height: 40,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context)
                        .popUntil((route) => route.isFirst),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGreen,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text("Finished",
                        style: TextStyle(color: Colors.white, fontSize: 18)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 15),
          ],
        ),
      ),
    );
  }

  // REDUCED TEXT SIZE FOR DETAIL ROWS
  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(
                      color: Colors.grey,
                      fontSize: 13))), // Changed from 14 to 13
          Expanded(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style:
                      const TextStyle(fontSize: 13))), // Changed from 14 to 13
        ],
      ),
    );
  }
}
