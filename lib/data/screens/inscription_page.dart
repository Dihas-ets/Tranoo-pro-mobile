import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tranoo_pro/providers/auth_provider.dart' as myauth;
import 'package:tranoo_pro/services/user_service.dart';
import 'package:tranoo_pro/widgets/auth_message_popup.dart';
import 'package:tranoo_pro/utils/phone_country_config.dart';
import 'package:tranoo_pro/utils/auth_config.dart';
import 'package:tranoo_pro/widgets/registration_location_section.dart';
import 'avant_home.dart';
import 'package:dio/dio.dart';
import 'package:tranoo_pro/l10n/app_localizations.dart';
import 'package:tranoo_pro/utils/api_error_message.dart';
import 'package:tranoo_pro/services/pro_social_auth_service.dart';
import 'package:tranoo_pro/widgets/pro_social_sign_in_buttons.dart';
// CAPTCHA mobile désactivé — web uniquement pour l'instant.
// import 'package:tranoo_pro/config/turnstile_config.dart';
// import 'package:tranoo_pro/utils/turnstile_captcha.dart';

import 'connexion_page.dart'; // Assurez-vous que ce fichier existe
import 'pro_otp_page.dart';

class InscriptionPage extends StatefulWidget {
  const InscriptionPage({
    super.key,
    this.initialNom,
    this.initialPrenoms,
    this.socialProviderId,
    this.socialSubject,
    this.socialEmail,
  });

  const InscriptionPage.social({
    super.key,
    required this.initialNom,
    required this.initialPrenoms,
    required this.socialProviderId,
    required this.socialSubject,
    this.socialEmail,
  });

  final String? initialNom;
  final String? initialPrenoms;
  final String? socialProviderId;
  final String? socialSubject;
  final String? socialEmail;

  @override
  State<InscriptionPage> createState() => _InscriptionPageState();
}

class _InscriptionPageState extends State<InscriptionPage> {
  static const _privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: 'https://tranoo.store/politique-de-confidentialite',
  );
  static const _termsOfUseUrl = String.fromEnvironment(
    'TERMS_OF_USE_URL',
    defaultValue: 'https://tranoo.store/conditions-utilisation',
  );

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  final ScrollController _registrationScrollController = ScrollController();

  // Contrôleurs pour les champs du formulaire
  final TextEditingController _nomController = TextEditingController();
  final TextEditingController _prenomController = TextEditingController();
  final TextEditingController _telephoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _referralController = TextEditingController();
  CapturedProfileLocation? _profileLocation;
  // Contrôleurs pour les champs véhicule (chauffeur)
  final TextEditingController _immatriculationController =
      TextEditingController();
  final TextEditingController _vehiculeTypeController = TextEditingController();
  final TextEditingController _vehiculeMarqueController =
      TextEditingController();
  final TextEditingController _vehiculeModeleController =
      TextEditingController();
  final TextEditingController _vehiculeAnneeController =
      TextEditingController();
  final TextEditingController _vehiculeCouleurController =
      TextEditingController();
  final UserService _userService = UserService();
  final ProSocialAuthService _socialAuthService = ProSocialAuthService();

  String? selectedCountry;
  String? selectedCountryCode;
  String? selectedRole;
  String? _socialProviderId;
  String? _typeVendeur; // Pour la sélection du type de vendeur
  int _currentStep = 0; // 0: authentification, 1: profil professionnel

  PhoneCountryConfig get _phoneCountry => kPhoneCountries.firstWhere(
        (c) => c.name == selectedCountry,
        orElse: () => kPhoneCountries.first,
      );

  List<Map<String, dynamic>> get countries => kPhoneCountries
      .map(
        (c) => <String, dynamic>{
          'name': c.name,
          'code': c.code,
          'flag': c.flag,
          'minDigits': c.minDigits,
          'maxDigits': c.maxDigits,
        },
      )
      .toList();

  Map<String, dynamic> get _selectedCountryMap {
    if (selectedCountry == null) return countries.first;
    for (final c in countries) {
      if (c['name'] == selectedCountry) return c;
    }
    return countries.first;
  }

  final List<String> roles = [
    'Transitaire',
    'Vendeur',
    'Chauffeur',
  ];
  final TextEditingController _entrepriseController = TextEditingController();
  bool _isLoading = false;
  bool _hasAcceptedLegalTerms = false;
  bool _showLegalConsentError = false;
  bool _showSocialCongratulations = false;
  myauth.AuthProvider? _pendingAuthProvider;
  String? _registrationChallengeId;
  String? _verificationToken;
  bool _registrationIsSocial = false;
  bool _obscurePasswordReg = true;
  bool _obscureConfirmReg = true;
  double _passwordStrength = 0.0;
  String _passwordStrengthLabel = '';
  Color _passwordStrengthColor = Colors.transparent;

  void _updatePasswordStrength(String value) {
    double score = 0;
    if (value.isNotEmpty) {
      if (value.length >= 6) score += 0.3; // minimum
      if (value.length >= 8) score += 0.2; // recommandé
      if (RegExp(r'[A-Z]').hasMatch(value)) score += 0.15;
      if (RegExp(r'[a-z]').hasMatch(value)) score += 0.15;
      if (RegExp(r'\\d').hasMatch(value)) score += 0.1;
      if (RegExp(r'[!@#\\$%^&*(),.?":{}|<>_\\-]').hasMatch(value)) score += 0.1;
      if (score > 1) score = 1;
    }

    String label;
    Color color;
    if (score == 0) {
      label = '';
      color = Colors.transparent;
    } else if (score < 0.4) {
      label = 'Faible';
      color = Colors.red;
    } else if (score < 0.7) {
      label = 'Moyen';
      color = Colors.orange;
    } else if (score < 0.9) {
      label = 'Fort';
      color = Colors.lightGreen;
    } else {
      label = 'Super fort';
      color = Colors.green;
    }

    setState(() {
      _passwordStrength = score;
      _passwordStrengthLabel = label;
      _passwordStrengthColor = color;
    });
  }

  Widget _buildLegalConsent() {
    const linkStyle = TextStyle(
      color: Color(0xFF0461B6),
      decoration: TextDecoration.underline,
      fontWeight: FontWeight.w600,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          value: _hasAcceptedLegalTerms,
          onChanged: _isLoading
              ? null
              : (value) => setState(() {
                    _hasAcceptedLegalTerms = value ?? false;
                    if (_hasAcceptedLegalTerms) {
                      _showLegalConsentError = false;
                    }
                  }),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Text(l10n.registrationLegalAgreementPrefix),
                InkWell(
                  onTap: () => _openLegalLink(_termsOfUseUrl),
                  child: Text(l10n.termsOfUse, style: linkStyle),
                ),
                Text(l10n.registrationLegalAgreementJoiner),
                InkWell(
                  onTap: () => _openLegalLink(_privacyPolicyUrl),
                  child: Text(
                    l10n.registrationPrivacyPolicyLabel,
                    style: linkStyle,
                  ),
                ),
                const Text('.'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLegalConsentSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildLegalConsent(),
        if (_showLegalConsentError)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.registrationConsentRequired,
                style: const TextStyle(
                  color: Colors.red,
                  fontSize: 13,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openLegalLink(String url) async {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.registrationLegalLinkOpenError)),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // Initialiser le pays par défaut (Bénin)
    selectedCountry = kPhoneCountries.first.name;
    selectedCountryCode = kPhoneCountries.first.code;
    selectedRole = null;
    _socialProviderId = widget.socialProviderId;
    _nomController.text = widget.initialNom ?? '';
    _prenomController.text = widget.initialPrenoms ?? '';
    _emailController.text = widget.socialEmail ?? '';
    if (_socialProviderId != null) {
      _registrationIsSocial = true;
      _currentStep = 1;
      _showSocialCongratulations = true;
    }
  }

  @override
  void dispose() {
    _nomController.dispose();
    _prenomController.dispose();
    _telephoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _referralController.dispose();
    _immatriculationController.dispose();
    _vehiculeTypeController.dispose();
    _vehiculeMarqueController.dispose();
    _vehiculeModeleController.dispose();
    _vehiculeAnneeController.dispose();
    _vehiculeCouleurController.dispose();
    _entrepriseController.dispose();
    _registrationScrollController.dispose();
    _pendingAuthProvider?.abortRegistration();
    super.dispose();
  }

  Future<void> _signInSocial({
    required Future<ProSocialAuthResult?> Function() signIn,
  }) async {
    setState(() => _isLoading = true);
    final auth = context.read<myauth.AuthProvider>();
    _pendingAuthProvider = auth;
    auth.beginRegistration();
    var keepRegistrationInProgress = false;
    try {
      final outcome = await _socialAuthService.resolveSignIn(
        signIn: signIn,
        userService: _userService,
      );
      if (outcome == null || !mounted) return;

      if (outcome.requiresOnboarding) {
        final social = outcome.socialResult;
        setState(() {
          _hasAcceptedLegalTerms = false;
          _showLegalConsentError = false;
          _socialProviderId = social.providerId;
          _nomController.text = social.nom;
          _prenomController.text = social.prenoms;
          _emailController.text = social.email ?? '';
          _registrationIsSocial = true;
          _currentStep = 1;
          _showSocialCongratulations = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _registrationScrollController.hasClients) {
            _registrationScrollController.jumpTo(0);
          }
        });
        keepRegistrationInProgress = true;
        return;
      }

      await auth.completeRegistration(outcome.profile);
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
    } catch (error) {
      final data = error is DioException ? error.response?.data : null;
      final message = data is Map && data['message'] is String
          ? data['message'].toString()
          : l10n.serviceTemporaryIssue;
      if (mounted) {
        AuthMessagePopup.showError(
          context,
          title: message,
          buttonText: l10n.retry,
        );
      }
    } finally {
      if (!keepRegistrationInProgress && auth.registrationInProgress) {
        auth.abortRegistration();
      }
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _requestRegistrationOtp() async {
    if (!_hasAcceptedLegalTerms) {
      setState(() => _showLegalConsentError = true);
      return;
    }

    final nom = _nomController.text.trim();
    final prenoms = _prenomController.text.trim();
    final phone = _telephoneController.text.trim();
    if (nom.isEmpty || prenoms.isEmpty) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Certains champs sont manquants.',
        subtitle: 'Renseignez votre nom et vos prénoms.',
      );
      return;
    }
    if (!_phoneCountry.isValidNationalNumber(phone)) {
      AuthMessagePopup.showError(
        context,
        title: 'Numéro invalide',
        subtitle: 'Entrez ${_phoneCountry.digitHint}.',
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final fullPhone = '${selectedCountryCode ?? '+229'}$phone';
      final prefs = await SharedPreferences.getInstance();
      final enteredReferral = _referralController.text.trim();
      final referralCode = enteredReferral.isNotEmpty
          ? enteredReferral
          : prefs.getString('pending_referral');
      final profile = <String, dynamic>{
        'nom': nom,
        'prenoms': prenoms,
        'telephone': fullPhone,
        if (referralCode != null && referralCode.isNotEmpty)
          'referralCode': referralCode,
      };

      final response = _socialProviderId == null
          ? await _userService.requestProRegistrationOtp(profile: profile)
          : await _requestSocialRegistrationOtp(profile);
      final data = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
      final challengeId = data['challengeId']?.toString();
      if (challengeId == null || challengeId.isEmpty) {
        throw StateError('La demande OTP est invalide.');
      }

      if (!mounted) return;
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute<Map<String, dynamic>>(
          builder: (_) => ProOtpPage.registration(
            challengeId: challengeId,
            telephone: fullPhone,
            expiresInSeconds:
                (data['expiresInSeconds'] as num?)?.toInt() ?? 600,
            profile: profile,
            isSocial: _socialProviderId != null,
          ),
        ),
      );
      if (!mounted) return;
      final verificationToken = result?['verificationToken']?.toString();
      final verifiedChallengeId = result?['challengeId']?.toString();
      if (verificationToken == null ||
          verificationToken.isEmpty ||
          verifiedChallengeId == null ||
          verifiedChallengeId.isEmpty) {
        return;
      }
      setState(() {
        _verificationToken = verificationToken;
        _registrationChallengeId = verifiedChallengeId;
        _registrationIsSocial = _socialProviderId != null;
        _currentStep = 1;
      });
    } catch (error) {
      var message = 'Impossible d’envoyer le code de vérification.';
      if (error is DioException && error.response?.data is Map) {
        final data = Map<String, dynamic>.from(error.response!.data as Map);
        message = ApiErrorMessage.fromMap(l10n, data);
      } else if (error is StateError) {
        message = error.message.toString();
      }
      if (mounted) {
        AuthMessagePopup.showError(
          context,
          title: message,
          buttonText: l10n.retry,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<Response> _requestSocialRegistrationOtp(
    Map<String, dynamic> profile,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('La session Google ou Apple a expiré.');
    }
    final idToken = await user.getIdToken(true);
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Jeton Firebase indisponible.');
    }
    return _userService.requestProSocialOtp(
      idToken: idToken,
      profile: profile,
    );
  }

  Map<String, dynamic> _completedProfilePayload() {
    final nationalPhone = _telephoneController.text.trim();
    final fullPhone = nationalPhone.isEmpty
        ? null
        : '${selectedCountryCode ?? '+229'}$nationalPhone';
    final role =
        selectedRole == 'Vendeur' ? 'vendeur' : selectedRole!.toLowerCase();
    final location = _profileLocation;
    return {
      'nom': _nomController.text.trim(),
      'prenoms': _prenomController.text.trim(),
      if (fullPhone != null) 'telephone': fullPhone,
      'role': role,
      if (_emailController.text.trim().isNotEmpty)
        'email': _emailController.text.trim(),
      if (_referralController.text.trim().isNotEmpty)
        'referralCode': _referralController.text.trim(),
      if (role == 'vendeur')
        'vendeurType': _typeVendeur == 'vendeurVehicules'
            ? 'vehicules'
            : _typeVendeur == 'vendeurPieces'
                ? 'pieces'
                : _typeVendeur == 'vendeurMotos'
                    ? 'motos'
                    : 'mixte',
      if (role == 'transitaire')
        'entreprise': _entrepriseController.text.trim(),
      if (location != null) ...{
        'latitude': location.latitude,
        'longitude': location.longitude,
        'adresse': location.address,
        'ville': location.city,
        'fournisseurProfil': {
          if (fullPhone != null) 'telephone': fullPhone,
          'adresseTexte': location.address,
          'ville': location.city,
          'latitude': location.latitude,
          'longitude': location.longitude,
        },
      },
      if (role == 'chauffeur')
        'vehicule': {
          'immatriculation': _immatriculationController.text.trim(),
          'type': _vehiculeTypeController.text.trim(),
          'marque': _vehiculeMarqueController.text.trim(),
          'modele': _vehiculeModeleController.text.trim(),
          'annee': _vehiculeAnneeController.text.trim(),
          'couleur': _vehiculeCouleurController.text.trim(),
        },
    };
  }

  Future<void> _completeProfile() async {
    if (!_hasAcceptedLegalTerms) {
      setState(() => _showLegalConsentError = true);
      return;
    }

    if (selectedRole == null) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Choisissez votre rôle.',
        subtitle: 'Sélectionnez vendeur, transitaire ou chauffeur.',
      );
      return;
    }
    if (selectedRole == 'Transitaire' &&
        _entrepriseController.text.trim().isEmpty) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Ce champ est obligatoire.',
        subtitle: 'Veuillez renseigner votre entreprise.',
      );
      return;
    }
    if ((selectedRole == 'Vendeur' || selectedRole == 'Transitaire') &&
        _profileLocation == null) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Position requise',
        subtitle: 'Enregistrez votre position actuelle.',
      );
      return;
    }
    if (selectedRole == 'Chauffeur' &&
        (_immatriculationController.text.trim().isEmpty ||
            _vehiculeTypeController.text.trim().isEmpty ||
            _vehiculeMarqueController.text.trim().isEmpty ||
            _vehiculeModeleController.text.trim().isEmpty)) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Informations véhicule manquantes.',
        subtitle: 'Immatriculation, type, marque et modèle sont requis.',
      );
      return;
    }
    final challengeId = _registrationChallengeId;
    final verificationToken = _verificationToken;
    final isDirectSocialRegistration = _registrationIsSocial &&
        challengeId == null &&
        verificationToken == null;
    final nationalPhone = _telephoneController.text.trim();
    if ((!isDirectSocialRegistration && nationalPhone.isEmpty) ||
        (nationalPhone.isNotEmpty &&
            !_phoneCountry.isValidNationalNumber(nationalPhone))) {
      AuthMessagePopup.showError(
        context,
        title: nationalPhone.isEmpty
            ? 'Le numéro WhatsApp est requis.'
            : 'Numéro WhatsApp invalide.',
        subtitle: 'Entrez ${_phoneCountry.digitHint}.',
      );
      return;
    }
    final email = _emailController.text.trim();
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      AuthMessagePopup.showWarning(
        context,
        title: 'Adresse email invalide.',
      );
      return;
    }
    if (!isDirectSocialRegistration &&
        (challengeId == null || verificationToken == null)) {
      AuthMessagePopup.showError(
        context,
        title: 'La vérification WhatsApp a expiré.',
        subtitle: 'Recommencez l’inscription.',
      );
      return;
    }

    setState(() => _isLoading = true);
    final auth = context.read<myauth.AuthProvider>();
    auth.beginRegistration();
    try {
      final profile = _completedProfilePayload();
      final Response response;
      if (_registrationIsSocial) {
        final firebaseUser = FirebaseAuth.instance.currentUser;
        if (firebaseUser == null) {
          throw StateError('La session Google ou Apple a expiré.');
        }
        final idToken = await firebaseUser.getIdToken(true);
        if (idToken == null || idToken.isEmpty) {
          throw StateError('Jeton Firebase indisponible.');
        }
        response = isDirectSocialRegistration
            ? await _userService.completeProSocialProfile(
                idToken: idToken,
                profile: profile,
              )
            : await _userService.completeProSocialRegistration(
                idToken: idToken,
                challengeId: challengeId!,
                verificationToken: verificationToken!,
                profile: profile,
              );
      } else {
        response = await _userService.completeProRegistration(
          challengeId: challengeId!,
          verificationToken: verificationToken!,
          profile: profile,
        );
      }
      final data = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
      final customToken = data['customToken']?.toString();
      final user = data['user'];
      if (customToken == null || customToken.isEmpty || user is! Map) {
        throw StateError('La session reçue est invalide.');
      }
      await _userService.signInWithProCustomToken(customToken);
      await auth.completeRegistration(Map<String, dynamic>.from(user));

      final prefs = await SharedPreferences.getInstance();
      if (_referralController.text.trim().isEmpty) {
        await prefs.remove('pending_referral');
      }
      await prefs.setInt(
        'lastLoginTime',
        DateTime.now().millisecondsSinceEpoch,
      );
      if (!mounted) return;
      await AuthMessagePopup.showSuccess(
        context,
        title: 'Profil complété avec succès.',
        subtitle: 'Bienvenue sur Tranoo Pro !',
      );
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (_) => const AvantHome()),
        (_) => false,
      );
    } catch (error) {
      auth.abortRegistration();
      var message = 'Impossible de compléter votre profil.';
      if (error is DioException && error.response?.data is Map) {
        final data = Map<String, dynamic>.from(error.response!.data as Map);
        message = ApiErrorMessage.fromMap(l10n, data);
      } else if (error is StateError) {
        message = error.message.toString();
      }
      if (mounted) {
        AuthMessagePopup.showError(
          context,
          title: message,
          buttonText: l10n.retry,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildStepBar() {
    const active = Color(0xFFF8BF13);
    final inactive = Colors.grey.shade300;
    return Column(
      children: [
        Row(
          children: List.generate(2, (i) {
            final isActive = i <= _currentStep;
            return Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(right: i == 1 ? 0 : 8),
                decoration: BoxDecoration(
                  color: isActive ? active : inactive,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 10),
        Text(
          _currentStep == 0 ? 'Vérifier le numéro' : 'Compléter le profil',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _buildSocialCongratulationsContent({
    required double screenWidth,
    required double screenHeight,
    required bool isPortrait,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: screenHeight * (isPortrait ? 0.02 : 0.05)),
        Center(
          child: Image.asset(
            'assets/images/logo_connexion.png',
            width: screenWidth * (isPortrait ? 0.6 : 0.4),
            height: screenHeight * (isPortrait ? 0.15 : 0.2),
            fit: BoxFit.contain,
          ),
        ),
        SizedBox(height: screenHeight * 0.06),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: const BoxDecoration(
                  color: Color(0xFFE7F5EC),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF16834F),
                  size: 42,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                l10n.socialSignupSuccessTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF172B4D),
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.socialSignupSuccessBody,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.blueGrey.shade600,
                  fontSize: 16,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: screenHeight * 0.04),
        ElevatedButton(
          onPressed: () {
            setState(() => _showSocialCongratulations = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _registrationScrollController.hasClients) {
                _registrationScrollController.jumpTo(0);
              }
            });
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFF8BF13),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            l10n.socialSignupContinueButton,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Future<void> _openCountryPicker() async {
    final controller = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(countries);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: controller,
                        decoration: InputDecoration(
                          hintText: l10n.searchCountryCode,
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor: Colors.grey.shade100,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onChanged: (v) {
                          final q = v.trim().toLowerCase();
                          setModal(() {
                            filtered = countries.where((c) {
                              final name =
                                  (c['name'] ?? '').toString().toLowerCase();
                              final code =
                                  (c['code'] ?? '').toString().toLowerCase();
                              return name.contains(q) || code.contains(q);
                            }).toList();
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final c = filtered[index];
                          return ListTile(
                            leading: Text(
                              c['flag'] as String? ?? '',
                              style: const TextStyle(fontSize: 18),
                            ),
                            title: Text(c['name'] as String? ?? ''),
                            trailing: Text(
                              c['code'] as String? ?? '',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onTap: () {
                              setState(() {
                                selectedCountry = c['name'] as String?;
                                selectedCountryCode = c['code'] as String?;
                                _telephoneController.clear();
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Récupération des dimensions de l'écran
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final screenHeight = mediaQuery.size.height;
    final isPortrait = mediaQuery.orientation == Orientation.portrait;
    final bottomSafeArea = mediaQuery.padding.bottom;
    final bottomInset = mediaQuery.viewInsets.bottom;
    final isSimpleLayout = _currentStep < 2;

    return Scaffold(
      backgroundColor:
          isSimpleLayout ? const Color(0xFFF9FAFB) : const Color(0xFFF4F6FA),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _registrationScrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              isSimpleLayout
                  ? screenWidth * (isPortrait ? 0.05 : 0.1)
                  : screenWidth < 480
                      ? 20
                      : 32,
              isSimpleLayout ? screenHeight * (isPortrait ? 0.02 : 0.05) : 18,
              isSimpleLayout
                  ? screenWidth * (isPortrait ? 0.05 : 0.1)
                  : screenWidth < 480
                      ? 20
                      : 32,
              isSimpleLayout
                  ? (screenHeight * 0.03) + bottomSafeArea + bottomInset
                  : 18 + bottomInset,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isSimpleLayout ? screenWidth : 440,
                ),
                child: _showSocialCongratulations
                    ? _buildSocialCongratulationsContent(
                        screenWidth: screenWidth,
                        screenHeight: screenHeight,
                        isPortrait: isPortrait,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(
                            height: isSimpleLayout
                                ? screenHeight * (isPortrait ? 0.02 : 0.05)
                                : 18,
                          ),
                          Center(
                            child: Image.asset(
                              "assets/images/logo_connexion.png",
                              width: isSimpleLayout
                                  ? screenWidth * (isPortrait ? 0.6 : 0.4)
                                  : 220,
                              height: isSimpleLayout
                                  ? screenHeight * (isPortrait ? 0.15 : 0.2)
                                  : 82,
                              fit: BoxFit.contain,
                            ),
                          ),
                          if (_currentStep == 0) ...[
                            _buildStepBar(),
                            SizedBox(height: screenHeight * 0.02),
                            Text(
                              l10n.welcomeTranooPro,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize:
                                    screenWidth * (isPortrait ? 0.04 : 0.03),
                              ),
                            ),
                            SizedBox(
                              height: screenHeight * (isPortrait ? 0.03 : 0.06),
                            ),
                          ] else if (_currentStep == 1) ...[
                            _buildStepBar(),
                            SizedBox(height: screenHeight * 0.025),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                l10n.profileCompletionTitle,
                                style: const TextStyle(
                                  color: Color(0xFF172B4D),
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                l10n.profileCompletionSubtitle,
                                style: TextStyle(
                                  color: Colors.blueGrey.shade600,
                                  fontSize: 14,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            SizedBox(height: screenHeight * 0.025),
                          ] else ...[
                            const SizedBox(height: 14),
                            Text(
                              'Complétez votre profil',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF172B4D),
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.welcomeTranooPro,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.blueGrey.shade600,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 18),
                            _buildStepBar(),
                            const SizedBox(height: 18),
                          ],
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(isSimpleLayout ? 0 : 22),
                            decoration: isSimpleLayout
                                ? null
                                : BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                        color: const Color(0xFFE7EBF1)),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF172B4D)
                                            .withValues(alpha: 0.06),
                                        blurRadius: 28,
                                        offset: const Offset(0, 12),
                                      ),
                                    ],
                                  ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_currentStep == 0) ...[
                                  // Step 1: nom, prénoms, mail, code parrainage, téléphone + warning WhatsApp
                                  buildTextFieldWithController(
                                    controller: _nomController,
                                    label: "Nom",
                                    icon: Icons.person,
                                    placeholder: "Jean",
                                    screenWidth: screenWidth,
                                    screenHeight: screenHeight,
                                    isPortrait: isPortrait,
                                  ),
                                  SizedBox(height: screenHeight * 0.02),
                                  buildTextFieldWithController(
                                    controller: _prenomController,
                                    label: "Prénom(s)",
                                    icon: Icons.person_outline,
                                    placeholder: "Dupont",
                                    screenWidth: screenWidth,
                                    screenHeight: screenHeight,
                                    isPortrait: isPortrait,
                                  ),
                                  SizedBox(height: screenHeight * 0.02),
                                  buildTextFieldWithController(
                                    controller: _referralController,
                                    label: "Code de parrainage (optionnel)",
                                    icon: Icons.card_giftcard,
                                    placeholder: "Ex: TRN-ABCD1234",
                                    screenWidth: screenWidth,
                                    screenHeight: screenHeight,
                                    isPortrait: isPortrait,
                                  ),
                                  SizedBox(height: screenHeight * 0.02),
                                  Row(
                                    children: [
                                      InkWell(
                                        onTap: _openCountryPicker,
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border:
                                                Border.all(color: Colors.grey),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                _selectedCountryMap['flag']
                                                        ?.toString() ??
                                                    '',
                                                style: const TextStyle(
                                                    fontSize: 16),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                selectedCountryCode ?? '+229',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              const Icon(
                                                  Icons.keyboard_arrow_down,
                                                  size: 18),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TextField(
                                          controller: _telephoneController,
                                          keyboardType: TextInputType.number,
                                          maxLength: _phoneCountry.maxDigits,
                                          decoration: InputDecoration(
                                            labelText: l10n.whatsappNumber,
                                            hintText:
                                                'WhatsApp · ${_phoneCountry.digitHint}',
                                            prefixIcon: AuthConfig
                                                .whatsAppPhonePrefixIcon(),
                                            counterText: '',
                                            filled: true,
                                            fillColor: Colors.white,
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF3CD),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                          color: const Color(0xFFFFC107)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: const [
                                        Icon(
                                          Icons.warning_amber_rounded,
                                          color: Color(0xFF8A6D3B),
                                        ),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Utilisez un numéro joignable sur WhatsApp : il servira aux OTP et aux échanges entre notre équipe et les utilisateurs.',
                                            style: TextStyle(
                                              color: Color(0xFF8A6D3B),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(height: screenHeight * 0.02),
                                  _buildLegalConsentSection(),
                                  SizedBox(height: screenHeight * 0.02),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton(
                                      onPressed: _isLoading
                                          ? null
                                          : _requestRegistrationOtp,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFFF8BF13),
                                        foregroundColor: Colors.black,
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 14),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      child: _isLoading
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.black,
                                              ),
                                            )
                                          : const Text(
                                              'Recevoir un code OTP',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  ProSocialSignInButtons(
                                    isLoading: _isLoading,
                                    title: 'Ou vous inscrire avec',
                                    onGooglePressed: () => _signInSocial(
                                      signIn:
                                          _socialAuthService.signInWithGoogle,
                                    ),
                                    onApplePressed: () => _signInSocial(
                                      signIn:
                                          _socialAuthService.signInWithApple,
                                    ),
                                  ),
                                ],
                                if (_currentStep == 1) ...[
                                  // Rôle et champs liés, après la création du compte.
                                  if (_registrationIsSocial &&
                                      _registrationChallengeId == null) ...[
                                    Row(
                                      children: [
                                        InkWell(
                                          onTap: _openCountryPicker,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 12,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                  color: Colors.grey),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  _selectedCountryMap['flag']
                                                          ?.toString() ??
                                                      '',
                                                  style: const TextStyle(
                                                      fontSize: 16),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  selectedCountryCode ?? '+229',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                const Icon(
                                                  Icons.keyboard_arrow_down,
                                                  size: 18,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _telephoneController,
                                            keyboardType: TextInputType.number,
                                            maxLength: _phoneCountry.maxDigits,
                                            decoration: InputDecoration(
                                              labelText:
                                                  '${l10n.whatsappNumber} (facultatif)',
                                              hintText: 'Facultatif',
                                              prefixIcon: AuthConfig
                                                  .whatsAppPhonePrefixIcon(),
                                              counterText: '',
                                              filled: true,
                                              fillColor: Colors.white,
                                              border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Vous pourrez l’ajouter plus tard.',
                                        style: TextStyle(
                                          color: Colors.blueGrey.shade600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    SizedBox(height: screenHeight * 0.02),
                                  ],
                                  Focus(
                                    onFocusChange: (hasFocus) {
                                      setState(() {});
                                    },
                                    child: Builder(
                                      builder: (context) {
                                        final focusNode = Focus.of(context);
                                        final bool isFocused =
                                            focusNode.hasFocus;

                                        return DropdownButtonFormField<String>(
                                          decoration: InputDecoration(
                                            labelText: l10n.roleLabel,
                                            labelStyle: TextStyle(
                                              color: Colors.grey,
                                              fontSize: screenWidth *
                                                  (isPortrait ? 0.04 : 0.03),
                                            ),
                                            prefixIcon: Icon(
                                              Icons.person_outline,
                                              color: isFocused
                                                  ? const Color(0xFFF8BF13)
                                                  : Colors.grey,
                                              size: screenWidth *
                                                  (isPortrait ? 0.06 : 0.04),
                                            ),
                                            filled: true,
                                            fillColor: Colors.white,
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                              vertical: screenHeight * 0.02,
                                              horizontal: screenWidth * 0.04,
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: BorderSide(
                                                color: isFocused
                                                    ? const Color(0xFFF8BF13)
                                                    : Colors.grey,
                                                width: 2,
                                              ),
                                            ),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: const BorderSide(
                                                  color: Colors.grey),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: const BorderSide(
                                                color: Color(0xFFF8BF13),
                                              ),
                                            ),
                                          ),
                                          value: selectedRole,
                                          items: roles.map((role) {
                                            return DropdownMenuItem(
                                              value: role,
                                              child: Text(
                                                role,
                                                style: TextStyle(
                                                  fontSize: screenWidth *
                                                      (isPortrait
                                                          ? 0.04
                                                          : 0.03),
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                          onChanged: (value) {
                                            setState(() {
                                              selectedRole = value;
                                            });
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                  if (selectedRole == 'Transitaire') ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    buildTextFieldWithController(
                                      controller: _entrepriseController,
                                      label: "Entreprise",
                                      icon: Icons.business,
                                      placeholder: "Nom de l'entreprise",
                                      screenWidth: screenWidth,
                                      screenHeight: screenHeight,
                                      isPortrait: isPortrait,
                                    ),
                                  ],
                                  if (selectedRole == 'Vendeur') ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    _buildTypeVendeurSelector(
                                        screenWidth, screenHeight, isPortrait),
                                  ],
                                  if (selectedRole == 'Vendeur' ||
                                      selectedRole == 'Transitaire') ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    RegistrationLocationSection(
                                      userRole: selectedRole == 'Vendeur'
                                          ? 'vendeur'
                                          : 'transitaire',
                                      onChanged: (loc) {
                                        setState(() => _profileLocation = loc);
                                      },
                                    ),
                                  ],
                                  if (selectedRole == 'Chauffeur') ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE3F2FD),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                            color: const Color(0xFF2196F3)),
                                      ),
                                      child: Row(
                                        children: const [
                                          Icon(Icons.info_outline,
                                              color: Color(0xFF1976D2)),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Informations de votre véhicule (obligatoire pour la sécurité)',
                                              style: TextStyle(
                                                color: Color(0xFF1976D2),
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(height: screenHeight * 0.02),
                                    buildTextFieldWithController(
                                      controller: _immatriculationController,
                                      label: "Numéro d'immatriculation",
                                      icon: Icons.confirmation_number,
                                      placeholder: "Ex: 1234-AB-01",
                                      screenWidth: screenWidth,
                                      screenHeight: screenHeight,
                                      isPortrait: isPortrait,
                                    ),
                                    SizedBox(height: screenHeight * 0.02),
                                    buildTextFieldWithController(
                                      controller: _vehiculeTypeController,
                                      label: "Type de véhicule",
                                      icon: Icons.directions_car,
                                      placeholder: "Ex: Moto, Voiture, Camion",
                                      screenWidth: screenWidth,
                                      screenHeight: screenHeight,
                                      isPortrait: isPortrait,
                                    ),
                                    SizedBox(height: screenHeight * 0.02),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: buildTextFieldWithController(
                                            controller:
                                                _vehiculeMarqueController,
                                            label: "Marque",
                                            icon: Icons.branding_watermark,
                                            placeholder: "Ex: Toyota",
                                            screenWidth: screenWidth,
                                            screenHeight: screenHeight,
                                            isPortrait: isPortrait,
                                          ),
                                        ),
                                        SizedBox(width: screenWidth * 0.02),
                                        Expanded(
                                          child: buildTextFieldWithController(
                                            controller:
                                                _vehiculeModeleController,
                                            label: "Modèle",
                                            icon: Icons.description,
                                            placeholder: "Ex: Corolla",
                                            screenWidth: screenWidth,
                                            screenHeight: screenHeight,
                                            isPortrait: isPortrait,
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: screenHeight * 0.02),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: buildTextFieldWithController(
                                            controller:
                                                _vehiculeAnneeController,
                                            label: "Année",
                                            icon: Icons.calendar_today,
                                            placeholder: "Ex: 2020",
                                            screenWidth: screenWidth,
                                            screenHeight: screenHeight,
                                            isPortrait: isPortrait,
                                          ),
                                        ),
                                        SizedBox(width: screenWidth * 0.02),
                                        Expanded(
                                          child: buildTextFieldWithController(
                                            controller:
                                                _vehiculeCouleurController,
                                            label: "Couleur",
                                            icon: Icons.color_lens,
                                            placeholder: "Ex: Rouge",
                                            screenWidth: screenWidth,
                                            screenHeight: screenHeight,
                                            isPortrait: isPortrait,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  if (!_registrationIsSocial) ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    TextField(
                                      controller: _emailController,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.done,
                                      decoration: InputDecoration(
                                        labelText:
                                            'Adresse email (facultative)',
                                        prefixIcon:
                                            const Icon(Icons.email_outlined),
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (_registrationIsSocial &&
                                      _registrationChallengeId == null) ...[
                                    SizedBox(height: screenHeight * 0.02),
                                    _buildLegalConsentSection(),
                                  ],
                                  SizedBox(height: screenHeight * 0.02),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      ElevatedButton(
                                        onPressed: _isLoading
                                            ? null
                                            : () async {
                                                if (!_hasAcceptedLegalTerms) {
                                                  setState(() =>
                                                      _showLegalConsentError =
                                                          true);
                                                  return;
                                                }
                                                if (selectedRole == null) {
                                                  AuthMessagePopup.showWarning(
                                                    context,
                                                    title:
                                                        'Certains champs sont manquants.',
                                                    subtitle:
                                                        'Veuillez compléter les informations requises.',
                                                  );
                                                  return;
                                                }
                                                if (selectedRole ==
                                                        'Transitaire' &&
                                                    _entrepriseController.text
                                                        .trim()
                                                        .isEmpty) {
                                                  AuthMessagePopup.showWarning(
                                                    context,
                                                    title:
                                                        'Ce champ est obligatoire.',
                                                    subtitle:
                                                        'Veuillez renseigner votre entreprise.',
                                                  );
                                                  return;
                                                }
                                                if (selectedRole ==
                                                        'Chauffeur' &&
                                                    (_immatriculationController.text.trim().isEmpty ||
                                                        _vehiculeTypeController
                                                            .text
                                                            .trim()
                                                            .isEmpty ||
                                                        _vehiculeMarqueController
                                                            .text
                                                            .trim()
                                                            .isEmpty ||
                                                        _vehiculeModeleController
                                                            .text
                                                            .trim()
                                                            .isEmpty)) {
                                                  AuthMessagePopup.showWarning(
                                                    context,
                                                    title:
                                                        'Informations véhicule manquantes.',
                                                    subtitle:
                                                        'Immatriculation, type, marque et modèle sont requis.',
                                                  );
                                                  return;
                                                }
                                                if ((selectedRole ==
                                                            'Vendeur' ||
                                                        selectedRole ==
                                                            'Transitaire') &&
                                                    _profileLocation == null) {
                                                  AuthMessagePopup.showWarning(
                                                    context,
                                                    title: 'Position requise',
                                                    subtitle:
                                                        'Enregistrez votre position actuelle pour continuer.',
                                                  );
                                                  return;
                                                }
                                                await _completeProfile();
                                              },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFF8BF13),
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 14),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                        ),
                                        child: _isLoading
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.black,
                                                ),
                                              )
                                            : const Text(
                                                'Terminer mon profil',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                      ),
                                      const SizedBox(height: 4),
                                      TextButton(
                                        onPressed: () =>
                                            setState(() => _currentStep = 0),
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF0461B6),
                                        ),
                                        child: Text(l10n.back),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_currentStep == 2) ...[
                            // Step 3: mot de passe
                            Focus(
                              onFocusChange: (hasFocus) {
                                setState(() {});
                              },
                              child: TextField(
                                controller: _passwordController,
                                onChanged: _updatePasswordStrength,
                                obscureText: _obscurePasswordReg,
                                decoration: InputDecoration(
                                  labelText: l10n.password,
                                  hintText: l10n.passwordMin8,
                                  labelStyle: TextStyle(
                                    color: Colors.grey,
                                    fontSize: screenWidth *
                                        (isPortrait ? 0.04 : 0.03),
                                  ),
                                  prefixIcon: Icon(
                                    Icons.lock,
                                    color: Colors.grey,
                                    size: screenWidth *
                                        (isPortrait ? 0.06 : 0.04),
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePasswordReg
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscurePasswordReg =
                                            !_obscurePasswordReg;
                                      });
                                    },
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide:
                                        const BorderSide(color: Colors.grey),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide:
                                        const BorderSide(color: Colors.grey),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                        color: Color(0xFFF8BF13)),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (_passwordStrengthLabel.isNotEmpty)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: _passwordStrength,
                                      minHeight: 6,
                                      backgroundColor: Colors.grey.shade300,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        _passwordStrengthColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Force du mot de passe: $_passwordStrengthLabel',
                                    style: TextStyle(
                                      color: _passwordStrengthColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            SizedBox(height: screenHeight * 0.02),
                            Focus(
                              onFocusChange: (hasFocus) {
                                setState(() {});
                              },
                              child: TextField(
                                controller: _confirmPasswordController,
                                obscureText: _obscureConfirmReg,
                                decoration: InputDecoration(
                                  labelText: l10n.confirmPassword,
                                  hintText: l10n.retypePassword,
                                  labelStyle: TextStyle(
                                    color: Colors.grey,
                                    fontSize: screenWidth *
                                        (isPortrait ? 0.04 : 0.03),
                                  ),
                                  prefixIcon: Icon(
                                    Icons.lock,
                                    color: Colors.grey,
                                    size: screenWidth *
                                        (isPortrait ? 0.06 : 0.04),
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscureConfirmReg
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscureConfirmReg =
                                            !_obscureConfirmReg;
                                      });
                                    },
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide:
                                        const BorderSide(color: Colors.grey),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide:
                                        const BorderSide(color: Colors.grey),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                        color: Color(0xFFF8BF13)),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(height: screenHeight * 0.02),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _isLoading
                                        ? null
                                        : () =>
                                            setState(() => _currentStep = 1),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.black,
                                      side: const BorderSide(
                                          color: Color(0xFFF8BF13)),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: Text(l10n.back),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ElevatedButton(
                                    onPressed: _isLoading
                                        ? null
                                        : () async {
                                            if (_nomController.text
                                                    .trim()
                                                    .isEmpty ||
                                                _prenomController.text
                                                    .trim()
                                                    .isEmpty ||
                                                _telephoneController.text
                                                    .trim()
                                                    .isEmpty ||
                                                _passwordController.text
                                                    .trim()
                                                    .isEmpty ||
                                                _confirmPasswordController.text
                                                    .trim()
                                                    .isEmpty ||
                                                selectedRole == null ||
                                                selectedCountry == null) {
                                              AuthMessagePopup.showWarning(
                                                context,
                                                title:
                                                    'Certains champs sont manquants.',
                                                subtitle:
                                                    'Veuillez compléter les informations requises.',
                                              );
                                              return;
                                            }

                                            if (selectedRole == 'Transitaire' &&
                                                _entrepriseController.text
                                                    .trim()
                                                    .isEmpty) {
                                              AuthMessagePopup.showWarning(
                                                context,
                                                title:
                                                    'Ce champ est obligatoire.',
                                                subtitle:
                                                    'Veuillez renseigner votre entreprise.',
                                              );
                                              return;
                                            }

                                            if ((selectedRole == 'Vendeur' ||
                                                    selectedRole ==
                                                        'Transitaire') &&
                                                _profileLocation == null) {
                                              AuthMessagePopup.showWarning(
                                                context,
                                                title: 'Position requise',
                                                subtitle:
                                                    'Enregistrez votre position actuelle.',
                                              );
                                              return;
                                            }

                                            if (selectedRole == 'Chauffeur' &&
                                                (_immatriculationController.text.trim().isEmpty ||
                                                    _vehiculeTypeController.text
                                                        .trim()
                                                        .isEmpty ||
                                                    _vehiculeMarqueController
                                                        .text
                                                        .trim()
                                                        .isEmpty ||
                                                    _vehiculeModeleController
                                                        .text
                                                        .trim()
                                                        .isEmpty)) {
                                              AuthMessagePopup.showWarning(
                                                context,
                                                title:
                                                    'Informations véhicule manquantes.',
                                                subtitle:
                                                    'Immatriculation, type, marque et modèle sont requis.',
                                              );
                                              return;
                                            }

                                            final phone = _telephoneController
                                                .text
                                                .trim();
                                            if (!_phoneCountry
                                                .isValidNationalNumber(phone)) {
                                              AuthMessagePopup.showError(
                                                context,
                                                title: 'Numéro invalide',
                                                subtitle:
                                                    'Entrez ${_phoneCountry.digitHint}.',
                                              );
                                              return;
                                            }

                                            final cc =
                                                selectedCountryCode ?? '+229';
                                            final email =
                                                syntheticEmailFromPhone(
                                              cc,
                                              phone,
                                              app: TranooAuthApp.pro,
                                            );

                                            if (_passwordController
                                                    .text.length <
                                                8) {
                                              AuthMessagePopup.showError(
                                                context,
                                                title:
                                                    'Le mot de passe doit contenir au moins 8 caractères.',
                                              );
                                              return;
                                            }

                                            if (_passwordController.text !=
                                                _confirmPasswordController
                                                    .text) {
                                              AuthMessagePopup.showError(
                                                context,
                                                title:
                                                    'Les mots de passe ne correspondent pas.',
                                              );
                                              return;
                                            }

                                            setState(() => _isLoading = true);
                                            final auth = context
                                                .read<myauth.AuthProvider>();
                                            auth.beginRegistration();
                                            try {
                                              // --- CAPTCHA mobile (désactivé, web uniquement) ---
                                              // final captchaToken =
                                              //     await TurnstileCaptcha.requestToken(
                                              //   context,
                                              // );
                                              // if (isTurnstileConfigured &&
                                              //     (captchaToken == null ||
                                              //         captchaToken.isEmpty)) {
                                              //   AuthMessagePopup.showError(
                                              //     context,
                                              //     title: 'Contrôle de sécurité requis',
                                              //     subtitle:
                                              //         'Veuillez valider le contrôle de sécurité pour continuer.',
                                              //   );
                                              //   return;
                                              // }

                                              final fullPhone =
                                                  (selectedCountryCode ??
                                                          '+229') +
                                                      phone;
                                              final loc = _profileLocation;
                                              Map<String, dynamic>?
                                                  fournisseurProfil;
                                              if (loc != null &&
                                                  (selectedRole == 'Vendeur' ||
                                                      selectedRole ==
                                                          'Transitaire')) {
                                                fournisseurProfil = {
                                                  'telephone': fullPhone,
                                                  'adresseTexte': loc.address,
                                                  'ville': loc.city,
                                                  'latitude': loc.latitude,
                                                  'longitude': loc.longitude,
                                                };
                                              }

                                              final prefs =
                                                  await SharedPreferences
                                                      .getInstance();
                                              final pendingReferral =
                                                  _referralController.text
                                                          .trim()
                                                          .isNotEmpty
                                                      ? _referralController.text
                                                          .trim()
                                                      : prefs.getString(
                                                          'pending_referral');

                                              final response =
                                                  await _userService
                                                      .registerUser(
                                                email: email,
                                                password: _passwordController
                                                    .text
                                                    .trim(),
                                                nom: _nomController.text.trim(),
                                                prenoms: _prenomController.text
                                                    .trim(),
                                                telephone: fullPhone,
                                                authApp: 'tranoo_pro',
                                                // Le backend accepte role='vendeur' uniquement.
                                                // Le type vendeur est porté par vendeurType.
                                                role: selectedRole == 'Vendeur'
                                                    ? 'vendeur'
                                                    : selectedRole!
                                                        .toLowerCase(),
                                                vendeurType: selectedRole ==
                                                        'Vendeur'
                                                    ? (_typeVendeur ==
                                                            'vendeurVehicules'
                                                        ? 'vehicules'
                                                        : _typeVendeur ==
                                                                'vendeurPieces'
                                                            ? 'pieces'
                                                            : _typeVendeur ==
                                                                    'vendeurMotos'
                                                                ? 'motos'
                                                                : 'mixte')
                                                    : null,
                                                entreprise: selectedRole ==
                                                        'Transitaire'
                                                    ? _entrepriseController.text
                                                        .trim()
                                                    : null,
                                                // Vendeur: on retire RC + IFU à l'inscription
                                                registreCommerce: null,
                                                numeroIFU: null,
                                                latitude: loc?.latitude,
                                                longitude: loc?.longitude,
                                                adresse: loc?.address,
                                                ville: loc?.city,
                                                fournisseurProfil:
                                                    fournisseurProfil,
                                                referralCode: pendingReferral,
                                                // captchaToken: captchaToken,
                                                vehiculeImmatriculation:
                                                    selectedRole == 'Chauffeur'
                                                        ? _immatriculationController
                                                            .text
                                                            .trim()
                                                        : null,
                                                vehiculeType: selectedRole ==
                                                        'Chauffeur'
                                                    ? _vehiculeTypeController
                                                        .text
                                                        .trim()
                                                    : null,
                                                vehiculeMarque: selectedRole ==
                                                        'Chauffeur'
                                                    ? _vehiculeMarqueController
                                                        .text
                                                        .trim()
                                                    : null,
                                                vehiculeModele: selectedRole ==
                                                        'Chauffeur'
                                                    ? _vehiculeModeleController
                                                        .text
                                                        .trim()
                                                    : null,
                                                vehiculeAnnee: selectedRole ==
                                                        'Chauffeur'
                                                    ? _vehiculeAnneeController
                                                        .text
                                                        .trim()
                                                    : null,
                                                vehiculeCouleur: selectedRole ==
                                                        'Chauffeur'
                                                    ? _vehiculeCouleurController
                                                        .text
                                                        .trim()
                                                    : null,
                                              );

                                              if (response.data is Map) {
                                                final data =
                                                    response.data as Map;
                                                final referralError =
                                                    data['referralError']
                                                        ?.toString();
                                                final referralInfo =
                                                    data['referral'];

                                                if (referralError != null &&
                                                    referralError.isNotEmpty) {
                                                  AuthMessagePopup.showWarning(
                                                    context,
                                                    title: referralError,
                                                  );
                                                } else if (referralInfo
                                                        is Map &&
                                                    referralInfo['status'] !=
                                                        null) {
                                                  final status =
                                                      referralInfo['status']
                                                          ?.toString();
                                                  final amount = referralInfo[
                                                          'rewardAmount']
                                                      ?.toString();
                                                  final isAgent =
                                                      referralInfo['isAgent'] ==
                                                          true;
                                                  var message =
                                                      'Code de parrainage enregistré (statut: $status)';
                                                  if (isAgent &&
                                                      amount != null) {
                                                    message =
                                                        'Compte créé avec succès, parrainage agent validé.';
                                                  }
                                                  AuthMessagePopup.showSuccess(
                                                    context,
                                                    title: message,
                                                  );
                                                }
                                              }

                                              if (pendingReferral != null &&
                                                  _referralController.text
                                                      .trim()
                                                      .isEmpty) {
                                                await prefs
                                                    .remove('pending_referral');
                                              }

                                              // Seed AuthProvider depuis la réponse register
                                              // (évite GET /me avant que Mongo soit prêt).
                                              Map<String, dynamic>?
                                                  registeredUser;
                                              if (response.data is Map &&
                                                  (response.data as Map)['user']
                                                      is Map) {
                                                registeredUser =
                                                    Map<String, dynamic>.from(
                                                  (response.data as Map)['user']
                                                      as Map,
                                                );
                                              }
                                              await auth.completeRegistration(
                                                registeredUser,
                                              );

                                              if (!mounted) return;

                                              if (auth.user == null) {
                                                await auth.reloadUser(
                                                    maxAttempts: 6);
                                              }

                                              if (!mounted) return;
                                              await AuthMessagePopup
                                                  .showSuccess(
                                                context,
                                                title:
                                                    'Compte créé avec succès.',
                                                subtitle:
                                                    'Bienvenue sur Tranoo Pro !',
                                              );

                                              if (!mounted) return;
                                              Navigator.pushAndRemoveUntil(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (context) =>
                                                      const AvantHome(),
                                                ),
                                                (route) => false,
                                              );
                                            } catch (e) {
                                              auth.abortRegistration();
                                              var title =
                                                  'Une erreur est survenue.';
                                              String? subtitle;
                                              if (e is DioException &&
                                                  e.response?.data is Map) {
                                                final data =
                                                    Map<String, dynamic>.from(
                                                  e.response!.data as Map,
                                                );
                                                title = ApiErrorMessage.fromMap(
                                                    l10n, data);
                                              } else if (e.toString().contains(
                                                    'email-already-in-use',
                                                  )) {
                                                title =
                                                    'Un compte existe déjà avec ce numéro.';
                                                subtitle =
                                                    'Connectez-vous ou utilisez un autre numéro.';
                                              } else if (e.toString().contains(
                                                    'weak-password',
                                                  )) {
                                                title =
                                                    'Le mot de passe doit contenir au moins 8 caractères.';
                                              } else if (e
                                                      .toString()
                                                      .contains('network') ||
                                                  e.toString().contains(
                                                      'SocketException') ||
                                                  e.toString().contains(
                                                      'Failed host lookup')) {
                                                title =
                                                    'Impossible de se connecter au serveur.';
                                                subtitle =
                                                    'Vérifiez votre connexion internet.';
                                              } else if (e
                                                      .toString()
                                                      .contains('server') ||
                                                  e
                                                      .toString()
                                                      .contains('500') ||
                                                  e
                                                      .toString()
                                                      .contains('503')) {
                                                title =
                                                    'Notre service rencontre un problème temporaire.';
                                                subtitle =
                                                    'Veuillez réessayer plus tard.';
                                              }
                                              if (!mounted) return;
                                              AuthMessagePopup.showError(
                                                context,
                                                title: title,
                                                subtitle: subtitle,
                                                buttonText: l10n.retry,
                                              );
                                            } finally {
                                              if (mounted) {
                                                setState(
                                                    () => _isLoading = false);
                                              }
                                            }
                                          },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFF8BF13),
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: _isLoading
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.black,
                                            ),
                                          )
                                        : const Text(
                                            "S'inscrire",
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          SizedBox(height: isPortrait ? 12 : 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                l10n.alreadyHaveAccount,
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize:
                                      screenWidth * (isPortrait ? 0.04 : 0.03),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const ConnexionPage(),
                                    ),
                                  );
                                },
                                child: Text(
                                  l10n.signInTitle,
                                  style: TextStyle(
                                    color: const Color(0xFF0461B6),
                                    fontWeight: FontWeight.bold,
                                    fontSize: screenWidth *
                                        (isPortrait ? 0.04 : 0.03),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: isPortrait ? 12 : 10),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Nouveau builder de champ avec contrôleur
  Widget buildTextFieldWithController({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool isPassword = false,
    String? placeholder,
    required double screenWidth,
    required double screenHeight,
    required bool isPortrait,
  }) {
    return Focus(
      onFocusChange: (hasFocus) {
        setState(() {});
      },
      child: Builder(
        builder: (context) {
          final focusNode = Focus.of(context);
          final bool isFocused = focusNode.hasFocus;

          return TextField(
            controller: controller,
            obscureText: isPassword,
            decoration: InputDecoration(
              labelText: label,
              hintText: placeholder,
              labelStyle: TextStyle(
                color: Colors.grey,
                fontSize: screenWidth * (isPortrait ? 0.04 : 0.03),
              ),
              prefixIcon: Icon(
                icon,
                color: isFocused ? const Color(0xFFF8BF13) : Colors.grey,
                size: screenWidth * (isPortrait ? 0.06 : 0.04),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.symmetric(
                vertical: screenHeight * 0.02,
                horizontal: screenWidth * 0.04,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: isFocused ? const Color(0xFFF8BF13) : Colors.grey,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.grey),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFF8BF13)),
              ),
            ),
          );
        },
      ),
    );
  }

  // Widget pour la sélection du type de vendeur
  Widget _buildTypeVendeurSelector(
      double screenWidth, double screenHeight, bool isPortrait) {
    // Initialiser par défaut à "vendeur" (mixte) pour la compatibilité
    if (_typeVendeur == null) {
      _typeVendeur = 'vendeur';
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(screenWidth * 0.04),
      decoration: BoxDecoration(
        color: const Color(0xFFF8BF13).withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFF8BF13).withOpacity(0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.category,
                color: const Color(0xFFF8BF13),
                size: screenWidth * 0.05,
              ),
              SizedBox(width: screenWidth * 0.02),
              Text(
                "Type de vendeur",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: screenWidth * (isPortrait ? 0.04 : 0.03),
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          SizedBox(height: screenHeight * 0.01),
          Text(
            "Sélectionnez ce que vous vendez principalement",
            style: TextStyle(
              fontSize: screenWidth * (isPortrait ? 0.03 : 0.025),
              color: Colors.grey[600],
            ),
          ),
          SizedBox(height: screenHeight * 0.02),

          // Options radio
          _buildRadioOption(
            'vendeur',
            'Vendeur mixte',
            'Je vends des véhicules ET des pièces',
            Icons.category,
            screenWidth,
            screenHeight,
            isPortrait,
          ),

          _buildRadioOption(
            'vendeurVehicules',
            'Vendeur de véhicules',
            'Je vends uniquement des véhicules',
            Icons.directions_car,
            screenWidth,
            screenHeight,
            isPortrait,
          ),

          _buildRadioOption(
            'vendeurMotos',
            'Vendeur de motos',
            'Je vends uniquement des motos',
            Icons.motorcycle,
            screenWidth,
            screenHeight,
            isPortrait,
          ),

          _buildRadioOption(
            'vendeurPieces',
            'Vendeur de pièces',
            'Je vends uniquement des pièces détachées',
            Icons.build,
            screenWidth,
            screenHeight,
            isPortrait,
          ),
        ],
      ),
    );
  }

  Widget _buildRadioOption(
    String value,
    String title,
    String description,
    IconData icon,
    double screenWidth,
    double screenHeight,
    bool isPortrait,
  ) {
    return Padding(
      padding: EdgeInsets.only(bottom: screenHeight * 0.01),
      child: RadioListTile<String>(
        value: value,
        groupValue: _typeVendeur,
        onChanged: (newValue) {
          setState(() {
            _typeVendeur = newValue;
          });
        },
        title: Row(
          children: [
            Icon(
              icon,
              color: _typeVendeur == value
                  ? const Color(0xFFF8BF13)
                  : Colors.grey[600],
              size: screenWidth * 0.04,
            ),
            SizedBox(width: screenWidth * 0.02),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: screenWidth * (isPortrait ? 0.035 : 0.025),
                  color: _typeVendeur == value
                      ? const Color(0xFFF8BF13)
                      : Colors.black,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: EdgeInsets.only(left: screenWidth * 0.06),
          child: Text(
            description,
            style: TextStyle(
              color: Colors.grey[600],
              fontSize: screenWidth * (isPortrait ? 0.03 : 0.02),
            ),
          ),
        ),
        activeColor: const Color(0xFFF8BF13),
        contentPadding: EdgeInsets.zero,
      ),
    );
  }
}
