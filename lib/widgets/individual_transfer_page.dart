import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:telebirrbybr7/screens/bank_amount_page.dart';
import 'package:telebirrbybr7/services/telebirr_account_storage.dart';

class IndividualTransferPage extends StatefulWidget {
  const IndividualTransferPage({super.key});

  @override
  State<IndividualTransferPage> createState() => _IndividualTransferPageState();
}

class _IndividualTransferPageState extends State<IndividualTransferPage> {
  int _currentIndex = 0;

  final List<String> sliderImages = [
    'images/banner1.jpg',
    'images/banner2.jpg',
  ];

  final TextEditingController _numberController = TextEditingController();
  List<SavedTelebirrAccount> _savedAccounts = [];
  bool _isButtonEnabled = false;
  bool _isLoadingAccounts = true;
  String? _accountsError;

  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _numberController.addListener(_checkInput);
    _loadSavedAccounts();
  }

  Future<void> _loadSavedAccounts() async {
    try {
      final accounts = await TelebirrAccountStorage.load();
      if (!mounted) return;
      setState(() {
        _savedAccounts = accounts;
        _isLoadingAccounts = false;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _accountsError = 'Could not load saved contacts: ${error.message}';
        _isLoadingAccounts = false;
      });
    }
  }

  void _checkInput() {
    setState(() {
      _isButtonEnabled = _numberController.text.length == 9;
    });
  }

  void _handleNext() {
    final number = _numberController.text.trim();
    SavedTelebirrAccount? savedAccount;
    final normalizedNumber = TelebirrAccountStorage.normalizePhone(number);
    for (final account in _savedAccounts) {
      if (TelebirrAccountStorage.normalizePhone(account.phoneNumber) ==
          normalizedNumber) {
        savedAccount = account;
        break;
      }
    }
    final name = savedAccount?.firstName ?? 'Individual';
    final fullName = savedAccount?.fullName ?? '';
    _openTransfer(
      name: name,
      fullName: fullName,
      number: number,
    );
  }

  void _openTransfer({
    required String name,
    required String fullName,
    required String number,
  }) {
    _focusNode.unfocus();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BankAmountPage(
          accountName: name,
          accountNumber: number,
          bankName: fullName.isEmpty ? name : fullName,
          isFromQr: false,
          isTelebirrTransfer: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _numberController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Send Money to Individual',
          style: TextStyle(
              color: Colors.black, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: Stack(
        children: [
          GestureDetector(
            onTap: () {
              _focusNode.unfocus();
            },
            child: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 10),

                  /// 🔹 Slider
                  CarouselSlider(
                    options: CarouselOptions(
                      autoPlay: true,
                      aspectRatio: 39 / 9,
                      viewportFraction: 0.9,
                      onPageChanged: (index, reason) {
                        setState(() {
                          _currentIndex = index;
                        });
                      },
                    ),
                    items: sliderImages.map((imagePath) {
                      return Container(
                        width: MediaQuery.of(context).size.width,
                        margin: const EdgeInsets.symmetric(horizontal: 5.0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            imagePath,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                              color: Colors.grey[300],
                              child: const Icon(LucideIcons.imageOff),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  /// 🔹 Indicator
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0, bottom: 8.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(sliderImages.length, (i) {
                        final isActive = i == _currentIndex;
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3.0),
                          width: 8.0,
                          height: 8.0,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.green, width: 0.8),
                          ),
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 50),
                              width: isActive ? 4.0 : 0,
                              height: isActive ? 4.0 : 0,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.green,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),

                  const SizedBox(height: 13),

                  /// 🔹 Input Card
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Please Enter Mobile Number",
                          style: TextStyle(color: Colors.black87, fontSize: 17),
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: _numberController,
                          focusNode: _focusNode,
                          keyboardType: TextInputType.phone,
                          maxLength: 9,
                          textAlignVertical: TextAlignVertical.center,
                          style: const TextStyle(
                            fontSize: 16,
                            color: Colors.black,
                          ),
                          decoration: InputDecoration(
                            counterText: "",
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 14),
                            prefixIcon: Padding(
                              padding: const EdgeInsets.only(left: 12, top: 14),
                              child: Text(
                                "+251 ",
                                style: TextStyle(
                                  color: Colors.black.withValues(alpha: 1.0),
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.scanQrCode,
                                    color: Colors.lightGreen[600]),
                                const SizedBox(width: 12),
                                Icon(LucideIcons.contact,
                                    color: Colors.lightGreen[600]),
                                const SizedBox(width: 12),
                              ],
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide:
                                  BorderSide(color: Colors.lightGreen[400]!),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                  color: Colors.green, width: 2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),

                        /// 🔹 Button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _isButtonEnabled ? _handleNext : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  const Color.fromRGBO(2, 135, 208, 1),
                              disabledBackgroundColor:
                                  const Color.fromRGBO(2, 135, 208, 0.25),
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              surfaceTintColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              "Next",
                              style:
                                  TextStyle(color: Colors.white, fontSize: 17),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  /// Recent Header (outside container, no background)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "Recent",
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.normal),
                        ),
                      ],
                    ),
                  ),

                  /// Contacts Container
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _buildSavedAccounts(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedAccounts() {
    if (_isLoadingAccounts) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_accountsError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          _accountsError!,
          style: const TextStyle(color: Colors.red),
        ),
      );
    }

    if (_savedAccounts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'No saved Telebirr accounts. Add one in Apps first.',
        ),
      );
    }

    return Column(
      children: [
        for (var index = 0; index < _savedAccounts.length; index++) ...[
          if (index > 0) _buildDivider(),
          _buildRecentTile(_savedAccounts[index]),
        ],
      ],
    );
  }

  Widget _buildDivider() {
    return Padding(
      padding: const EdgeInsets.only(left: 40),
      child: Divider(
        height: 1,
        thickness: 0.5,
        color: Colors.grey[300],
      ),
    );
  }

  Widget _buildRecentTile(SavedTelebirrAccount account) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: const CircleAvatar(
        backgroundColor: Colors.amber,
        child: Icon(LucideIcons.user, color: Colors.white),
      ),
      title: Text(account.firstName, style: const TextStyle(fontSize: 15)),
      subtitle: Text(account.phoneNumber),
      trailing: const Icon(LucideIcons.chevronRight, color: Colors.grey),
      onTap: () => _openTransfer(
        name: account.firstName,
        fullName: account.fullName,
        number: account.phoneNumber,
      ),
    );
  }
}
