import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class UserIntroduction extends StatelessWidget {
  const UserIntroduction({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Icon(
          LucideIcons.user,
          color: Colors.white,
          size: 37,
        ),
        Text(
          "Selam, DANIEL",
          style: TextStyle(
            color: Colors.white70,
            fontSize: 18,
          ),
        ),
      ],
    );
  }
}
