import 'package:shared_preferences/shared_preferences.dart';

// BEGIN: first-run permission consent storage
class PermissionConsentStore {
  static const _setupPromptShownKey = 'permission_setup_prompt_shown';
  static const _smsConsentKey = 'sms_permission_consent';
  static const _cameraConsentKey = 'camera_permission_consent';

  static Future<bool> hasSeenSetupPrompt() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_setupPromptShownKey) ?? false;
  }

  static Future<void> markSetupPromptShown() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_setupPromptShownKey, true);
  }

  static Future<bool> hasSmsConsent() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_smsConsentKey) ?? false;
  }

  static Future<bool> hasCameraConsent() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_cameraConsentKey) ?? false;
  }

  static Future<void> saveConsents({
    required bool sms,
    required bool camera,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_smsConsentKey, sms);
    await preferences.setBool(_cameraConsentKey, camera);
  }
}
// END: first-run permission consent storage
