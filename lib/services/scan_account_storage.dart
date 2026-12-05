import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SavedScanAccount {
  const SavedScanAccount({
    required this.name,
    required this.number,
    required this.bankName,
    required this.isActive,
  });

  final String name;
  final String number;
  final String bankName;
  final bool isActive;

  SavedScanAccount copyWith({bool? isActive}) {
    return SavedScanAccount(
      name: name,
      number: number,
      bankName: bankName,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, Object> toJson() => {
        'name': name,
        'number': number,
        'bankName': bankName,
        'isActive': isActive,
      };

  factory SavedScanAccount.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('A saved scan account is invalid.');
    }

    final name = value['name'];
    final number = value['number'];
    final bankName = value['bankName'] ?? '';
    final isActive = value['isActive'] ?? false;
    if (name is! String ||
        number is! String ||
        bankName is! String ||
        isActive is! bool) {
      throw const FormatException('A saved scan account has invalid fields.');
    }

    return SavedScanAccount(
      name: name,
      number: number,
      bankName: bankName,
      isActive: isActive,
    );
  }
}

class ScanAccountStorage {
  static const _accountsKey = 'saved_scan_accounts';

  static Future<List<SavedScanAccount>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedAccounts = prefs.getString(_accountsKey);
    if (storedAccounts != null) {
      final decoded = jsonDecode(storedAccounts);
      if (decoded is! List) {
        throw const FormatException('Saved scan accounts must be a list.');
      }

      return _ensureSingleActive(
        decoded.map(SavedScanAccount.fromJson).toList(),
      );
    }

    final name = prefs.getString('saved_name') ?? '';
    final number = prefs.getString('saved_account') ?? '';
    if (name.isEmpty || number.isEmpty) return [];

    final migratedAccounts = [
      SavedScanAccount(
        name: name,
        number: number,
        bankName: prefs.getString('saved_bank') ?? '',
        isActive: true,
      ),
    ];
    final saved = await prefs.setString(
      _accountsKey,
      jsonEncode(migratedAccounts.map((account) => account.toJson()).toList()),
    );
    if (!saved) {
      throw StateError('Could not migrate the saved scan-pay account.');
    }

    return migratedAccounts;
  }

  static Future<bool> save(List<SavedScanAccount> accounts) async {
    final normalizedAccounts = _ensureSingleActive(accounts);
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(
      _accountsKey,
      jsonEncode(
        normalizedAccounts.map((account) => account.toJson()).toList(),
      ),
    );
  }

  static Future<SavedScanAccount?> loadActive() async {
    for (final account in await load()) {
      if (account.isActive) return account;
    }
    return null;
  }

  static List<SavedScanAccount> _ensureSingleActive(
    List<SavedScanAccount> accounts,
  ) {
    if (accounts.isEmpty) return accounts;

    final selectedIndex = accounts.indexWhere((account) => account.isActive);
    final activeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    return [
      for (var index = 0; index < accounts.length; index++)
        accounts[index].copyWith(isActive: index == activeIndex),
    ];
  }
}
