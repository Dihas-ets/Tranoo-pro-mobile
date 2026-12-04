import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:tranoo_pro/services/user_service.dart';

class ProSocialAuthResult {
  const ProSocialAuthResult({
    required this.providerId,
    required this.providerSubject,
    required this.credential,
    this.nom = '',
    this.prenoms = '',
    this.email,
    this.photo,
  });

  final String providerId;
  final String providerSubject;
  final String nom;
  final String prenoms;
  final String? email;
  final String? photo;
  final AuthCredential credential;
}

class ProSocialAuthOutcome {
  const ProSocialAuthOutcome({
    required this.socialResult,
    this.profile,
  });

  final ProSocialAuthResult socialResult;
  final Map<String, dynamic>? profile;

  bool get requiresOnboarding => profile == null;
}

class ProSocialAuthService {
  static const _googleServerClientId =
      String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static const _googleIosClientId =
      String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const _appleServiceId = String.fromEnvironment('APPLE_SERVICE_ID');
  static const _appleRedirectUri = String.fromEnvironment('APPLE_REDIRECT_URI');

  static Future<void>? _googleInitialization;

  Future<ProSocialAuthOutcome?> resolveSignIn({
    required Future<ProSocialAuthResult?> Function() signIn,
    required UserService userService,
  }) async {
    final socialResult = await signIn();
    if (socialResult == null) return null;

    final firebaseUser = FirebaseAuth.instance.currentUser;
    if (firebaseUser == null) {
      throw StateError('Session Firebase indisponible.');
    }
    final idToken = await firebaseUser.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Jeton Firebase indisponible.');
    }

    final response = await userService.resolveProSocialSession(
      idToken: idToken,
      nom: socialResult.nom,
      prenoms: socialResult.prenoms,
    );
    final data = response.data is Map
        ? Map<String, dynamic>.from(response.data as Map)
        : <String, dynamic>{};
    if (data['status'] == 'authenticated') {
      final profile = data['user'];
      if (profile is! Map) {
        throw StateError('Profil Tranoo Pro invalide.');
      }
      final customToken = data['customToken']?.toString();
      if (customToken != null && customToken.isNotEmpty) {
        await FirebaseAuth.instance.signOut();
        await userService.signInWithProCustomToken(customToken);
      }
      return ProSocialAuthOutcome(
        socialResult: socialResult,
        profile: Map<String, dynamic>.from(profile),
      );
    }
    if (data['status'] != 'onboarding_required') {
      throw StateError('Réponse de connexion sociale invalide.');
    }
    return ProSocialAuthOutcome(
      socialResult: ProSocialAuthResult(
        providerId: socialResult.providerId,
        providerSubject: socialResult.providerSubject,
        credential: socialResult.credential,
        nom: data['nom']?.toString().isNotEmpty == true
            ? data['nom'].toString()
            : socialResult.nom,
        prenoms: data['prenoms']?.toString().isNotEmpty == true
            ? data['prenoms'].toString()
            : socialResult.prenoms,
        email: data['email']?.toString() ?? socialResult.email,
        photo: data['photo']?.toString() ?? socialResult.photo,
      ),
    );
  }

  Future<ProSocialAuthResult?> signInWithGoogle() async {
    final account = await _authenticateGoogleAccount();
    if (account == null) return null;
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Google n’a pas fourni de jeton d’identification.');
    }
    await GoogleSignIn.instance.signOut();
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final userCredential =
        await FirebaseAuth.instance.signInWithCredential(credential);
    final names =
        _splitName(userCredential.user?.displayName ?? account.displayName);

    return ProSocialAuthResult(
      providerId: 'google.com',
      providerSubject: account.id,
      nom: names.$1,
      prenoms: names.$2,
      email: userCredential.user?.email ?? account.email,
      photo: userCredential.user?.photoURL ?? account.photoUrl,
      credential: credential,
    );
  }

  Future<ProSocialAuthResult?> signInWithApple() async {
    final result = await _requestAppleCredential();
    if (result == null) return null;
    final (appleCredential, rawNonce) = result;
    final idToken = appleCredential.identityToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Apple n’a pas fourni de jeton d’identification.');
    }
    final credential = OAuthProvider('apple.com').credential(
      idToken: idToken,
      rawNonce: rawNonce,
      accessToken: appleCredential.authorizationCode,
    );
    final userCredential =
        await FirebaseAuth.instance.signInWithCredential(credential);
    final names = _splitName(
      userCredential.user?.displayName,
      givenName: appleCredential.givenName,
      familyName: appleCredential.familyName,
    );
    final providerSubject = appleCredential.userIdentifier;
    if (providerSubject == null || providerSubject.isEmpty) {
      throw StateError('Apple n’a pas fourni l’identifiant du compte.');
    }
    return ProSocialAuthResult(
      providerId: 'apple.com',
      providerSubject: providerSubject,
      nom: names.$1,
      prenoms: names.$2,
      email: userCredential.user?.email ?? appleCredential.email,
      photo: userCredential.user?.photoURL,
      credential: credential,
    );
  }

  Future<GoogleSignInAccount?> _authenticateGoogleAccount() async {
    _googleInitialization ??= GoogleSignIn.instance.initialize(
      serverClientId:
          _googleServerClientId.isEmpty ? null : _googleServerClientId,
      clientId: _googleIosClientId.isEmpty ? null : _googleIosClientId,
    );
    await _googleInitialization;
    try {
      return await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  Future<(AuthorizationCredentialAppleID, String)?>
      _requestAppleCredential() async {
    final rawNonce = _generateNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    WebAuthenticationOptions? webAuthenticationOptions;
    if (Platform.isAndroid) {
      if (_appleServiceId.isEmpty || _appleRedirectUri.isEmpty) {
        throw StateError(
          'La connexion Apple sur Android doit être configurée.',
        );
      }
      webAuthenticationOptions = WebAuthenticationOptions(
        clientId: _appleServiceId,
        redirectUri: Uri.parse(_appleRedirectUri),
      );
    }
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
        webAuthenticationOptions: webAuthenticationOptions,
      );
      return (credential, rawNonce);
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }

  (String, String) _splitName(
    String? displayName, {
    String? givenName,
    String? familyName,
  }) {
    final first = givenName?.trim() ?? '';
    final last = familyName?.trim() ?? '';
    if (first.isNotEmpty || last.isNotEmpty) return (last, first);

    final parts = (displayName ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length < 2) return ('', parts.isEmpty ? '' : parts.first);
    return (parts.skip(1).join(' '), parts.first);
  }

  String _generateNonce([int length = 32]) {
    const characters =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => characters[random.nextInt(characters.length)],
    ).join();
  }
}
