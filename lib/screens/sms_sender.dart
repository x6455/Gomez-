import 'package:flutter/services.dart';
import 'package:telebirrbybr7/services/permission_consent.dart';

class SmsSender {
  static const _channel = MethodChannel('sms_sender');

  // BEGIN: consent-gated SMS operations
  static Future<bool> requestSendPermission() async {
    final granted = await _channel.invokeMethod<bool>('requestSendPermission');
    if (granted == null) {
      throw StateError('Android returned no SMS permission result.');
    }
    return granted;
  }

  /// Sends SMS via native Kotlin MethodChannel
  static Future<void> sendSms(String phone, String message) async {
    if (!await PermissionConsentStore.hasSmsConsent()) {
      throw StateError('SMS sending requires the user’s consent.');
    }

    try {
      await _channel.invokeMethod('sendSms', {
        'phone': phone,
        'message': message,
      });
    } on PlatformException catch (e) {
      print("SMS send error: ${e.message}");
      rethrow;
    }
  }
  // END: consent-gated SMS operations
}
