import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SavedTelebirrAccount {
  const SavedTelebirrAccount({
    required this.firstName,
    required this.fullName,
    required this.phoneNumber,
  });

  final String firstName;
  final String fullName;
  final String phoneNumber;

  Map<String, Object> toJson() => {
        'firstName': firstName,
        'fullName': fullName,
        'phoneNumber': phoneNumber,
      };

  factory SavedTelebirrAccount.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('A saved Telebirr account is invalid.');
    }

    final firstName = value['firstName'];
    final fullName = value['fullName'];
    final phoneNumber = value['phoneNumber'];
    if (firstName is! String || fullName is! String || phoneNumber is! String) {
      throw const FormatException(
        'A saved Telebirr account has invalid fields.',
      );
    }

    return SavedTelebirrAccount(
      firstName: firstName,
      fullName: fullName,
      phoneNumber: phoneNumber,
    );
  }
}

class TelebirrAccountStorage {
  static const _accountsKey = 'saved_telebirr_accounts';

  static Future<List<SavedTelebirrAccount>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedAccounts = prefs.getString(_accountsKey);

    if (storedAccounts != null) {
      final decoded = jsonDecode(storedAccounts);
      if (decoded is! List) {
        throw const FormatException('Saved Telebirr accounts must be a list.');
      }
      return decoded.map(SavedTelebirrAccount.fromJson).toList();
    }

    final firstName = prefs.getString('saved_telebirr_first_name') ?? '';
    final fullName = prefs.getString('saved_telebirr_full_name') ?? '';
    final phoneNumber = prefs.getString('saved_telebirr_phone') ?? '';
    if (firstName.isEmpty || phoneNumber.isEmpty) return [];

    final migratedAccounts = [
      SavedTelebirrAccount(
        firstName: firstName,
        fullName: fullName,
        phoneNumber: phoneNumber,
      ),
    ];
    await save(migratedAccounts);
    return migratedAccounts;
  }

  static Future<bool> save(List<SavedTelebirrAccount> accounts) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(
      _accountsKey,
      jsonEncode(accounts.map((account) => account.toJson()).toList()),
    );
  }

  static Future<bool> saveOrUpdate(
    SavedTelebirrAccount account,
  ) async {
    final accounts = await load();
    final normalizedPhone = normalizePhone(account.phoneNumber);
    final updatedAccounts = <SavedTelebirrAccount>[];
    var replaced = false;

    for (final existing in accounts) {
      if (normalizePhone(existing.phoneNumber) == normalizedPhone) {
        if (!replaced) {
          updatedAccounts.insert(0, account);
          replaced = true;
        }
      } else {
        updatedAccounts.add(existing);
      }
    }

    if (!replaced) {
      updatedAccounts.insert(0, account);
    }
    return save(updatedAccounts);
  }

  static String normalizePhone(String phoneNumber) {
    var normalized = phoneNumber.trim().replaceAll(RegExp(r'\D'), '');
    if (normalized.startsWith('251') && normalized.length > 9) {
      normalized = normalized.substring(3);
    }
    return normalized;
  }
}
