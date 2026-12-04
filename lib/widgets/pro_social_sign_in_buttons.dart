import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

class ProSocialSignInButtons extends StatelessWidget {
  const ProSocialSignInButtons({
    super.key,
    required this.isLoading,
    required this.onGooglePressed,
    required this.onApplePressed,
    this.title = 'Ou continuer avec',
  });

  final bool isLoading;
  final VoidCallback onGooglePressed;
  final VoidCallback onApplePressed;
  final String title;

  @override
  Widget build(BuildContext context) {
    final showGoogle = defaultTargetPlatform != TargetPlatform.iOS;
    final showApple = defaultTargetPlatform != TargetPlatform.android;
    if (!showGoogle && !showApple) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 12),
        if (showGoogle)
          OutlinedButton.icon(
            onPressed: isLoading ? null : onGooglePressed,
            icon: const Text(
              'G',
              style: TextStyle(
                color: Color(0xFF4285F4),
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            label: const Text('Continuer avec Google'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.black87,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        if (showGoogle && showApple) const SizedBox(height: 10),
        if (showApple)
          SizedBox(
            height: 52,
            child: SignInWithAppleButton(
              onPressed: isLoading ? null : onApplePressed,
              text: 'Continuer avec Apple',
              style: SignInWithAppleButtonStyle.black,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
      ],
    );
  }
}
