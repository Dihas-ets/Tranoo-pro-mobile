import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tranoo_pro/providers/auth_provider.dart' as myauth;
import 'package:tranoo_pro/services/user_service.dart';

import 'avant_home.dart';

class ProOtpPage extends StatefulWidget {
  const ProOtpPage.login({
    super.key,
    required this.challengeId,
    required this.telephone,
    required this.expiresInSeconds,
  })  : isRegistration = false,
        isSocial = false,
        profile = const <String, dynamic>{};

  const ProOtpPage.registration({
    super.key,
    required this.challengeId,
    required this.telephone,
    required this.expiresInSeconds,
    required this.profile,
    this.isSocial = false,
  }) : isRegistration = true;

  final bool isRegistration;
  final bool isSocial;
  final String challengeId;
  final String telephone;
  final int expiresInSeconds;
  final Map<String, dynamic> profile;

  @override
  State<ProOtpPage> createState() => _ProOtpPageState();
}

class _ProOtpPageState extends State<ProOtpPage> {
  final UserService _userService = UserService();
  final TextEditingController _codeController = TextEditingController();

  late String _challengeId;
  bool _isLoading = false;
  bool _profileCompletionStep = false;
  String? _verificationToken;

  @override
  void initState() {
    super.initState();
    _challengeId = widget.challengeId;
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _responseMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  String _errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['message'] is String) {
        return data['message'].toString();
      }
    }
    return 'Une erreur est survenue. Vérifiez votre connexion puis réessayez.';
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_errorMessage(error))),
    );
  }

  Future<void> _verifyCode() async {
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _showMessage('Entrez le code à 6 chiffres reçu sur WhatsApp.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      if (widget.isRegistration && widget.isSocial) {
        final response = await _userService.verifyProSocialOtp(
          challengeId: _challengeId,
          code: code,
        );
        final data = _responseMap(response.data);
        if (data['mode'] == 'link') {
          await _authenticate(data);
          return;
        }
        final verificationToken = data['verificationToken']?.toString();
        if (data['mode'] != 'register' ||
            verificationToken == null ||
            verificationToken.isEmpty) {
          throw StateError('La vérification n’a pas pu être finalisée.');
        }
        setState(() {
          _verificationToken = verificationToken;
          _profileCompletionStep = true;
          _codeController.clear();
        });
      } else if (widget.isRegistration) {
        final response = await _userService.verifyProRegistrationOtp(
          challengeId: _challengeId,
          code: code,
        );
        final data = _responseMap(response.data);
        final verificationToken = data['verificationToken']?.toString();
        if (data['accountCreated'] != true ||
            verificationToken == null ||
            verificationToken.isEmpty) {
          throw StateError('La vérification n’a pas pu être finalisée.');
        }
        setState(() {
          _verificationToken = verificationToken;
          _profileCompletionStep = true;
          _codeController.clear();
        });
      } else {
        final response = await _userService.verifyProLoginOtp(
          challengeId: _challengeId,
          code: code,
        );
        await _authenticate(_responseMap(response.data));
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resendCode() async {
    setState(() => _isLoading = true);
    try {
      final response = widget.isRegistration && widget.isSocial
          ? await _requestSocialOtp()
          : widget.isRegistration
              ? await _userService.requestProRegistrationOtp(
                  profile: widget.profile,
                )
              : await _userService.requestProLoginOtp(
                  telephone: widget.telephone,
                );
      final data = _responseMap(response.data);
      final challengeId = data['challengeId']?.toString();
      if (challengeId == null || challengeId.isEmpty) {
        throw StateError('La nouvelle demande OTP est invalide.');
      }
      setState(() {
        _challengeId = challengeId;
        _codeController.clear();
      });
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<Response> _requestSocialOtp() async {
    final firebaseUser = FirebaseAuth.instance.currentUser;
    if (firebaseUser == null) {
      throw StateError('La session Google ou Apple a expiré.');
    }
    final idToken = await firebaseUser.getIdToken(true);
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Jeton Firebase indisponible.');
    }
    return _userService.requestProSocialOtp(
      idToken: idToken,
      profile: widget.profile,
    );
  }

  Future<void> _authenticate(Map<String, dynamic> data) async {
    final customToken = data['customToken']?.toString();
    final profile = data['user'];
    if (customToken == null || customToken.isEmpty || profile is! Map) {
      throw StateError('La session reçue est invalide.');
    }

    final auth = context.read<myauth.AuthProvider>();
    auth.beginRegistration();
    try {
      if (widget.isSocial &&
          data['mode'] == 'link' &&
          FirebaseAuth.instance.currentUser != null) {
        await FirebaseAuth.instance.signOut();
      }
      await _userService.signInWithProCustomToken(customToken);
      await auth.completeRegistration(Map<String, dynamic>.from(profile));
    } catch (_) {
      auth.abortRegistration();
      rethrow;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      'lastLoginTime',
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute<void>(builder: (_) => const AvantHome()),
      (_) => false,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title =
        _profileCompletionStep ? 'Félicitations !' : 'Vérifiez votre numéro';
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Authentification Tranoo Pro'),
        backgroundColor: const Color(0xFFF4F6FA),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    size: 52,
                    color: Color(0xFFF8BF13),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _profileCompletionStep
                        ? 'Votre compte Tranoo Pro est créé. Choisissez maintenant votre rôle et renseignez les informations nécessaires à votre activité.'
                        : 'Nous avons envoyé un code WhatsApp au ${widget.telephone}.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade700, height: 1.4),
                  ),
                  const SizedBox(height: 28),
                  if (!_profileCompletionStep)
                    TextField(
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 24,
                        letterSpacing: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Code OTP',
                        hintText: '000000',
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _isLoading
                          ? null
                          : _profileCompletionStep
                              ? () {
                                  final verificationToken = _verificationToken;
                                  if (verificationToken == null ||
                                      verificationToken.isEmpty) {
                                    _showMessage(
                                      'La vérification a expiré. Recommencez l’inscription.',
                                    );
                                    return;
                                  }
                                  Navigator.of(context).pop(
                                    <String, dynamic>{
                                      'challengeId': _challengeId,
                                      'verificationToken': verificationToken,
                                    },
                                  );
                                }
                              : _verifyCode,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF8BF13),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : Text(
                              _profileCompletionStep
                                  ? 'Compléter mon profil'
                                  : 'Vérifier le code',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                  if (!_profileCompletionStep) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _isLoading ? null : _resendCode,
                      child: const Text('Renvoyer le code'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
