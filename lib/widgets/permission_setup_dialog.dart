import 'package:flutter/material.dart';

// BEGIN: first-run permission setup dialog
class PermissionSetupChoices {
  const PermissionSetupChoices({
    required this.sms,
    required this.camera,
  });

  final bool sms;
  final bool camera;
}

class PermissionSetupDialog extends StatefulWidget {
  const PermissionSetupDialog({
    super.key,
    required this.initialSmsConsent,
    required this.initialCameraConsent,
  });

  final bool initialSmsConsent;
  final bool initialCameraConsent;

  @override
  State<PermissionSetupDialog> createState() => _PermissionSetupDialogState();
}

class _PermissionSetupDialogState extends State<PermissionSetupDialog> {
  late bool _smsConsent = widget.initialSmsConsent;
  late bool _cameraConsent = widget.initialCameraConsent;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Privacy and permissions'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose optional access. Android will ask separately for each '
              'permission you select.',
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              key: const ValueKey('sms-consent-option'),
              contentPadding: EdgeInsets.zero,
              value: _smsConsent,
              onChanged: (value) =>
                  setState(() => _smsConsent = value ?? false),
              title: const Text('SMS'),
              subtitle: const Text(
                'Send transaction-related messages. The app does not read or '
                'upload your inbox.',
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            CheckboxListTile(
              key: const ValueKey('camera-consent-option'),
              contentPadding: EdgeInsets.zero,
              value: _cameraConsent,
              onChanged: (value) =>
                  setState(() => _cameraConsent = value ?? false),
              title: const Text('Camera'),
              subtitle: const Text(
                'Scan QR codes. The app does not record video in the background.',
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            PermissionSetupChoices(
              sms: _smsConsent,
              camera: _cameraConsent,
            ),
          ),
          child: const Text('Agree and continue'),
        ),
      ],
    );
  }
}
// END: first-run permission setup dialog
