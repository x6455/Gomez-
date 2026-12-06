import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

class BalanceInfo extends StatefulWidget {
  final String label;
  final double labelFontSize;
  final double balanceFontSize;
  final CrossAxisAlignment crossAxisAlignment;
  final bool isLabelBold;

  const BalanceInfo({
    super.key,
    required this.label,
    required this.labelFontSize,
    required this.balanceFontSize,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.isLabelBold = false,
  });

  @override
  State<BalanceInfo> createState() => _BalanceInfoState();
}

class _BalanceInfoState extends State<BalanceInfo> {
  bool showBalance = false;
  double _storedBalance = 45894.00; // Default matches your initial value

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  // Fetch the balance that SuccessPage is updating
  Future<void> _loadBalance() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      // Use the same key 'remaining_balance' used in SuccessPage
      _storedBalance = prefs.getDouble('remaining_balance') ?? 76894.00;
    });
  }

  void toggleBalanceVisibility() {
    setState(() {
      showBalance = !showBalance;
    });
  }

  String get balanceValue {
    switch (widget.label) {
      case 'Balance (ETB) ':
        // Format the stored balance with commas
        return NumberFormat('#,##0.00', 'en_US').format(_storedBalance);
      case 'Endekise (ETB) ':
        return '2,450.00';
      case 'Reward (ETB) ':
        return '0.00';
      default:
        return '0.00';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isMainBalance = widget.label == 'Balance (ETB) ';
    final bool isReward = widget.label == 'Reward (ETB) ';
    final bool isEndekise = widget.label == 'Endekise (ETB) ';
    final starSize = isMainBalance
        ? 20.0
        : isEndekise || isReward
            ? 11.0
            : widget.balanceFontSize;

    return Transform.translate(
      offset: isReward ? const Offset(-7, 0) : Offset.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isMainBalance
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: isMainBalance
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Text(
                widget.label,
                style: GoogleFonts.roboto(
                  // <-- Changed to GoogleFonts.roboto here
                  color: const Color.fromRGBO(247, 255, 234, 1),
                  fontSize: widget.labelFontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 7),
              InkWell(
                onTap: toggleBalanceVisibility,
                child: Icon(
                  showBalance ? Icons.visibility : Icons.visibility_off,
                  size: 13,
                  color: const Color.fromRGBO(247, 255, 234, 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Transform.translate(
            offset: isMainBalance ? const Offset(-9, 0) : Offset.zero,
            child: showBalance
                ? Text(
                    balanceValue,
                    textAlign:
                        isMainBalance ? TextAlign.center : TextAlign.start,
                    style: GoogleFonts.roboto(
                      fontSize: widget.balanceFontSize,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var index = 0; index < 6; index++)
                        Padding(
                          padding: EdgeInsets.only(
                            right: index == 5 ? 0 : starSize * 0.18,
                          ),
                          child: Image.asset(
                            'images/balance_star.png',
                            width: starSize,
                            height: starSize,
                            fit: BoxFit.contain,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
