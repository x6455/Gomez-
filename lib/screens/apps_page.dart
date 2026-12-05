import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:telebirrbybr7/screens/bank_amount_page.dart';
import 'package:telebirrbybr7/services/scan_account_storage.dart';
import 'package:telebirrbybr7/services/telebirr_account_storage.dart';

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});

  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _accountController = TextEditingController();

  // Telebirr Transfer Controllers
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  String selectedBankName = '';
  List<SavedScanAccount> _savedScanAccounts = [];
  bool _isLoading = false;
  bool _isLoadingAccounts = true;
  bool _isUpdatingActiveAccount = false;
  String? _scanAccountsError;
  bool _isTelebirrTransfer = false; // Toggle state

  @override
  void initState() {
    super.initState();
    _loadSavedAccount();
  }

  // Load data from storage
  Future<void> _loadSavedAccount() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final accounts = await ScanAccountStorage.load();
      final telebirrAccounts = await TelebirrAccountStorage.load();
      if (!mounted) return;
      setState(() {
        _savedScanAccounts = accounts;
        _isLoadingAccounts = false;
        if (telebirrAccounts.isNotEmpty) {
          _firstNameController.text = telebirrAccounts.first.firstName;
          _fullNameController.text = telebirrAccounts.first.fullName;
          _phoneController.text = telebirrAccounts.first.phoneNumber;
        } else {
          _firstNameController.text =
              prefs.getString('saved_telebirr_first_name') ?? '';
          _fullNameController.text =
              prefs.getString('saved_telebirr_full_name') ?? '';
          _phoneController.text = prefs.getString('saved_telebirr_phone') ?? '';
        }
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _scanAccountsError =
            'Could not load saved scan-pay accounts: ${error.message}';
        _isLoadingAccounts = false;
        _firstNameController.text =
            prefs.getString('saved_telebirr_first_name') ?? '';
        _fullNameController.text =
            prefs.getString('saved_telebirr_full_name') ?? '';
        _phoneController.text = prefs.getString('saved_telebirr_phone') ?? '';
      });
    }
  }

  // Save data to storage
  Future<void> _saveAccount() async {
    final name = _nameController.text.trim();
    final number = _accountController.text.trim();
    if (name.isEmpty || number.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please fill in all fields")),
      );
      return;
    }

    if (_scanAccountsError != null || _isLoadingAccounts) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Saved accounts are not ready yet")),
      );
      return;
    }

    setState(() => _isLoading = true);
    final updatedAccounts = [
      ..._savedScanAccounts,
      SavedScanAccount(
        name: name,
        number: number,
        bankName: selectedBankName,
        isActive: _savedScanAccounts.isEmpty,
      ),
    ];

    try {
      final saved = await ScanAccountStorage.save(updatedAccounts);
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not save account details")),
        );
        return;
      }

      setState(() {
        _savedScanAccounts = updatedAccounts;
        _nameController.clear();
        _accountController.clear();
        selectedBankName = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Account saved successfully!")),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  SavedScanAccount? get _activeScanAccount {
    for (final account in _savedScanAccounts) {
      if (account.isActive) return account;
    }
    return null;
  }

  Future<void> _activateScanAccount(int selectedIndex) async {
    if (_isUpdatingActiveAccount) return;
    final updatedAccounts = [
      for (var index = 0; index < _savedScanAccounts.length; index++)
        _savedScanAccounts[index].copyWith(isActive: index == selectedIndex),
    ];

    setState(() => _isUpdatingActiveAccount = true);
    try {
      final saved = await ScanAccountStorage.save(updatedAccounts);
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not update active account")),
        );
        return;
      }
      setState(() => _savedScanAccounts = updatedAccounts);
    } finally {
      if (mounted) setState(() => _isUpdatingActiveAccount = false);
    }
  }

  /// SCAN TRANSFER: Use the selected scan-pay account.
  void _bypassQRAndNavigate() {
    final account = _activeScanAccount;
    if (account == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_scanAccountsError ??
              "Save a scan-pay account and set it active first"),
        ),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BankAmountPage(
          accountName: account.name,
          accountNumber: account.number,
          bankName: account.bankName,
          isFromQr: true,
          isTelebirrTransfer: false,
        ),
      ),
    );
  }

  /// TELEBIRR TRANSFER: Navigate with telebirr-specific data
  Future<void> _telebirrTransferNavigate() async {
    if (_firstNameController.text.isEmpty || _phoneController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Please fill in First Name and Phone Number")),
      );
      return;
    }

    final account = SavedTelebirrAccount(
      firstName: _firstNameController.text.trim(),
      fullName: _fullNameController.text.trim(),
      phoneNumber: _phoneController.text.trim(),
    );
    await TelebirrAccountStorage.saveOrUpdate(account);

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BankAmountPage(
          accountName:
              _firstNameController.text, // First name shown on success page
          accountNumber: _phoneController.text, // Phone number (receipt only)
          bankName: _fullNameController.text, // Full name (receipt only)
          isFromQr: false,
          isTelebirrTransfer: true,
        ),
      ),
    );
  }

  // BANK SELECTION MODAL
  void _showBankSelection(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: const BoxDecoration(
            color: Color(0xFFF5F5F5),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 15),
              const Text("Choose Bank",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 15),
              Expanded(
                child: GridView.count(
                  crossAxisCount: 3,
                  padding: const EdgeInsets.all(16),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  children: [
                    _buildBankItem("No Bank", ""),
                    _buildBankItem("Abay Bank", "images/abay.jpg"),
                    _buildBankItem("Addis Bank S.C.", "images/addis.jpg"),
                    _buildBankItem("Ahadu Bank", "images/ahadu.jpg"),
                    _buildBankItem("Amhara Bank", "images/amara.jpg"),
                    _buildBankItem("Awash Bank", "images/Awash.png"),
                    _buildBankItem("Bank of Abyssinia", "images/abyssinia.jpg"),
                    _buildBankItem("Birhan Bank", "images/birhan.jpg"),
                    _buildBankItem("Bunna Bank", "images/bunna.jpg"),
                    _buildBankItem(
                        "Commercial Bank of Ethiopia", "images/cbe.png"),
                    _buildBankItem(
                        "Cooperative Bank of Oromia", "images/coop.jpg"),
                    _buildBankItem("Dashen Bank", "images/dashen.png"),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBankItem(String name, String imagePath) {
    return InkWell(
      onTap: () {
        setState(() => selectedBankName = name == "No Bank" ? '' : name);
        Navigator.pop(context);
      },
      child: Container(
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (imagePath.isNotEmpty)
              Image.asset(imagePath, width: 45, height: 45, fit: BoxFit.contain)
            else
              const Icon(LucideIcons.landmark, size: 45, color: Colors.grey),
            const SizedBox(height: 5),
            Text(name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
                maxLines: 2),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const telebirrGreen = Color.fromRGBO(141, 199, 63, 1);

    return Scaffold(
      appBar: AppBar(
        title: const Text("Apps & Accounts"),
        backgroundColor: telebirrGreen,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // TRANSFER MODE TOGGLE
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.arrowLeftRight,
                      color: telebirrGreen, size: 24),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      "Transfer Mode",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    "Scan",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: !_isTelebirrTransfer ? telebirrGreen : Colors.grey,
                    ),
                  ),
                  Switch(
                    value: _isTelebirrTransfer,
                    activeThumbColor: telebirrGreen,
                    onChanged: (value) {
                      setState(() {
                        _isTelebirrTransfer = value;
                      });
                    },
                  ),
                  Text(
                    "Telebirr",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _isTelebirrTransfer ? telebirrGreen : Colors.grey,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 25),

            // CONDITIONAL UI: Telebirr Transfer vs Scan Transfer
            if (_isTelebirrTransfer) ...[
              // TELEBIRR TRANSFER UI
              const Text("Telebirr Transfer",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),

              const Text("First Name",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              TextField(
                controller: _firstNameController,
                decoration: InputDecoration(
                  hintText: "Enter first name",
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),

              const SizedBox(height: 20),

              const Text("Full Name (Optional)",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              TextField(
                controller: _fullNameController,
                decoration: InputDecoration(
                  hintText: "Enter full name for receipt",
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),

              const SizedBox(height: 20),

              const Text("Phone Number",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  hintText: "Enter phone number",
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),

              const SizedBox(height: 40),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _telebirrTransferNavigate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: telebirrGreen,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text(
                    "CONTINUE TO PAYMENT",
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ] else ...[
              // SCAN TRANSFER UI (Existing)
              const Text("Link Bank Account",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 25),

              const Text("Select Bank",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => _showBankSelection(context),
                child: Container(
                  height: 50,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        selectedBankName.isEmpty ? '' : selectedBankName,
                        style: TextStyle(
                            color: selectedBankName.isEmpty
                                ? Colors.grey
                                : Colors.black,
                            fontSize: 16),
                      ),
                      const Icon(LucideIcons.chevronDown, color: Colors.grey),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              const Text("Account Name",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  hintText: "Enter full name",
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),

              const SizedBox(height: 20),

              const Text("Account Number",
                  style: TextStyle(color: Colors.grey, fontSize: 14)),
              const SizedBox(height: 8),
              TextField(
                controller: _accountController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: "Enter account number",
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),

              const SizedBox(height: 40),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _isLoading ||
                          _isLoadingAccounts ||
                          _scanAccountsError != null
                      ? null
                      : _saveAccount,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: telebirrGreen,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  child: _isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text("SAVE ACCOUNT",
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                ),
              ),

              const SizedBox(height: 20),
              _buildSavedScanAccounts(),

              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton.icon(
                  onPressed: _isLoadingAccounts || _isUpdatingActiveAccount
                      ? null
                      : _bypassQRAndNavigate,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: telebirrGreen, width: 1.5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(LucideIcons.zap, color: telebirrGreen),
                  label: const Text(
                    "INSTANT MERCHANT PAYMENT",
                    style: TextStyle(
                        color: telebirrGreen, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSavedScanAccounts() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Saved Scan-Pay Accounts",
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: _isLoadingAccounts
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              : _scanAccountsError != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _scanAccountsError!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    )
                  : _savedScanAccounts.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text("No scan-pay accounts saved yet."),
                        )
                      : Column(
                          children: [
                            for (var index = 0;
                                index < _savedScanAccounts.length;
                                index++) ...[
                              if (index > 0) const Divider(height: 1),
                              _buildSavedScanAccountTile(
                                _savedScanAccounts[index],
                                index,
                              ),
                            ],
                          ],
                        ),
        ),
      ],
    );
  }

  Widget _buildSavedScanAccountTile(
    SavedScanAccount account,
    int index,
  ) {
    return ListTile(
      title: Text(account.name),
      subtitle: Text(
        "${account.bankName.isEmpty ? 'No bank selected' : account.bankName}\n"
        "${account.number}",
      ),
      isThreeLine: true,
      trailing: Switch(
        value: account.isActive,
        activeThumbColor: const Color.fromRGBO(141, 199, 63, 1),
        onChanged: _isUpdatingActiveAccount
            ? null
            : (isActive) {
                if (isActive) _activateScanAccount(index);
              },
      ),
    );
  }
}
