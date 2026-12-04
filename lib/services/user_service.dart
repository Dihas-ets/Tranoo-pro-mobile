import 'package:flutter/material.dart';
import '../utils/role_redirect.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'blocked_user_service.dart';
import 'push_otp_service.dart';
import '../config/backend_config.dart';
import '../utils/phone_country_config.dart';

String getBaseUrl() => getApiBaseUrl();

class UserService extends ChangeNotifier {
  static final UserService _instance = UserService._internal();
  factory UserService() => _instance;
  UserService._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: getApiBaseUrl(),
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) async {
          if (error.response?.statusCode == 403) {
            final data = error.response?.data;
            if (data is Map && data['blocked'] == true) {
              await _handleUserBlocked(data['message'] ?? 'Compte bloqué');
            }
          }
          handler.next(error);
        },
      ),
    );
  }

  UserRole? _currentRole;
  String?
      _vendeurType; // 'mixte' | 'vehicules' | 'pieces' | 'motos' | null (compat)

  // =============================
  // IMPORTANT : URL DU BACKEND
  // Change uniquement `kUseProdBackend` dans `lib/config/backend_config.dart`
  // ou commente/décommente les lignes proposées dans ce fichier de config.
  // (Plus besoin de modifier toutes les classes/services à la main.)
  // =============================
  late final Dio _dio;

  Dio get dio => _dio;

  UserRole? get currentRole => _currentRole;
  String? get vendeurType => _vendeurType;
  bool get isTransitaire => _currentRole == UserRole.transitaire;
  bool get isVendeur => _currentRole == UserRole.vendeur;
  // Compat: ces flags reposent maintenant sur vendeurType (pas sur des rôles backend)
  bool get isVendeurVehicules => isVendeur && _vendeurType == 'vehicules';
  bool get isVendeurPieces => isVendeur && _vendeurType == 'pieces';
  bool get isVendeurMotos => isVendeur && _vendeurType == 'motos';
  bool get isChauffeur => _currentRole == UserRole.chauffeur;
  bool get isAgentCommercial => _currentRole == UserRole.agentCommercial;
  bool get isLivreur => _currentRole == UserRole.livreur;

  // Getters utilitaires pour la logique de vente
  bool get peutVendreVehicules =>
      isVendeur &&
      (_vendeurType == null ||
          _vendeurType == 'mixte' ||
          _vendeurType == 'vehicules');

  bool get peutVendrePieces =>
      isVendeur &&
      (_vendeurType == null ||
          _vendeurType == 'mixte' ||
          _vendeurType == 'pieces');

  bool get peutVendreMotos => isVendeur && _vendeurType == 'motos';

  void setRole(UserRole role) {
    _currentRole = role;
    notifyListeners();
  }

  void setVendeurType(String? vendeurType) {
    _vendeurType = vendeurType;
    notifyListeners();
  }

  // Ancien système WhatsApp OTP supprimé - Remplacé par Push Notifications

  void clearRole() {
    _currentRole = null;
    _vendeurType = null;
    notifyListeners();
  }

  Future<Response> requestProRegistrationOtp({
    required Map<String, dynamic> profile,
  }) {
    return _dio.post('/pro-auth/register/request-otp', data: profile);
  }

  Future<Response> verifyProRegistrationOtp({
    required String challengeId,
    required String code,
  }) {
    return _dio.post(
      '/pro-auth/register/verify-otp',
      data: {'challengeId': challengeId, 'code': code},
    );
  }

  Future<Response> completeProRegistration({
    required String challengeId,
    required String verificationToken,
    required Map<String, dynamic> profile,
  }) {
    return _dio.post(
      '/pro-auth/register/complete',
      data: {
        ...profile,
        'challengeId': challengeId,
        'verificationToken': verificationToken,
      },
    );
  }

  Future<Response> requestProLoginOtp({required String telephone}) {
    return _dio.post(
      '/pro-auth/login/request-otp',
      data: {'telephone': telephone},
    );
  }

  Future<Response> verifyProLoginOtp({
    required String challengeId,
    required String code,
  }) {
    return _dio.post(
      '/pro-auth/login/verify-otp',
      data: {'challengeId': challengeId, 'code': code},
    );
  }

  Future<Response> resolveProSocialSession({
    required String idToken,
    required String nom,
    required String prenoms,
  }) {
    return _dio.post(
      '/pro-auth/social/resolve',
      data: {'idToken': idToken, 'nom': nom, 'prenoms': prenoms},
    );
  }

  Future<Response> requestProSocialOtp({
    required String idToken,
    required Map<String, dynamic> profile,
  }) {
    return _dio.post(
      '/pro-auth/social/request-otp',
      data: {...profile, 'idToken': idToken},
    );
  }

  Future<Response> verifyProSocialOtp({
    required String challengeId,
    required String code,
  }) {
    return _dio.post(
      '/pro-auth/social/verify-otp',
      data: {'challengeId': challengeId, 'code': code},
    );
  }

  Future<Response> completeProSocialRegistration({
    required String idToken,
    required String challengeId,
    required String verificationToken,
    required Map<String, dynamic> profile,
  }) {
    return _dio.post(
      '/pro-auth/social/complete-registration',
      data: {
        ...profile,
        'idToken': idToken,
        'challengeId': challengeId,
        'verificationToken': verificationToken,
      },
    );
  }

  Future<Response> completeProSocialProfile({
    required String idToken,
    required Map<String, dynamic> profile,
  }) {
    return _dio.post(
      '/pro-auth/social/complete-profile',
      data: {...profile, 'idToken': idToken},
    );
  }

  Future<UserCredential> signInWithProCustomToken(String customToken) {
    return FirebaseAuth.instance.signInWithCustomToken(customToken);
  }

  // Inscription : crée l'utilisateur Firebase, puis l'enregistre dans MongoDB via le backend
  Future<Response> registerUser({
    required String email,
    required String password,
    required String nom,
    required String prenoms,
    required String telephone,
    required String role,
    required String authApp,
    String? vendeurType,
    String? fcmToken,
    String? entreprise,
    String? registreCommerce,
    String? numeroIFU,
    String? entrepriseProvenance,
    double? latitude,
    double? longitude,
    String? adresse,
    String? ville,
    Map<String, dynamic>? fournisseurProfil,
    String? referralCode,
    // Champs véhicule (livreur/chauffeur)
    String? vehiculeImmatriculation,
    String? vehiculeType,
    String? vehiculeMarque,
    String? vehiculeModele,
    String? vehiculeAnnee,
    String? vehiculeCouleur,
    String? captchaToken,
  }) async {
    UserCredential? credential;
    try {
      // 1. Création Firebase Auth
      credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final idToken = await credential.user!.getIdToken();

      // 2. Appel backend
      final Map<String, dynamic> data = {
        'email': email,
        'nom': nom,
        'prenoms': prenoms,
        'telephone': telephone,
        'role': role.toLowerCase(),
        'authApp': authApp,
        'fcmToken': fcmToken,
      };
      if (vendeurType != null) data['vendeurType'] = vendeurType;

      // Ajouter les champs spécifiques selon le rôle
      if (entreprise != null) data['entreprise'] = entreprise;
      if (registreCommerce != null) data['registreCommerce'] = registreCommerce;
      if (numeroIFU != null) data['numeroIFU'] = numeroIFU;
      if (entrepriseProvenance != null) {
        data['entrepriseProvenance'] = entrepriseProvenance;
      }
      if (latitude != null) data['latitude'] = latitude;
      if (longitude != null) data['longitude'] = longitude;
      if (adresse != null && adresse.isNotEmpty) data['adresse'] = adresse;
      if (ville != null && ville.isNotEmpty) data['ville'] = ville;
      if (fournisseurProfil != null)
        data['fournisseurProfil'] = fournisseurProfil;
      if (referralCode != null) data['referralCode'] = referralCode;
      if (captchaToken != null && captchaToken.isNotEmpty) {
        data['captchaToken'] = captchaToken;
      }

      // Ajouter les données véhicule (livreur/chauffeur)
      if (vehiculeImmatriculation != null ||
          vehiculeType != null ||
          vehiculeMarque != null) {
        data['vehicule'] = {
          if (vehiculeImmatriculation != null)
            'immatriculation': vehiculeImmatriculation,
          if (vehiculeType != null) 'type': vehiculeType,
          if (vehiculeMarque != null) 'marque': vehiculeMarque,
          if (vehiculeModele != null) 'modele': vehiculeModele,
          if (vehiculeAnnee != null) 'annee': int.tryParse(vehiculeAnnee),
          if (vehiculeCouleur != null) 'couleur': vehiculeCouleur,
        };
      }

      final response = await _dio.post(
        '/auth/register',
        data: data,
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );
      return response;
    } catch (e) {
      // Si l'appel backend échoue après la création Firebase, rollback : suppression du user Firebase
      if (credential != null && credential.user != null) {
        try {
          await credential.user!.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Connexion par numéro national + indicatif (email Firebase synthétique).
  Future<UserCredential> loginWithPhone({
    required String countryCode,
    required String nationalNumber,
    required String password,
    TranooAuthApp app = TranooAuthApp.pro,
  }) {
    final email = syntheticEmailFromPhone(
      countryCode,
      nationalNumber,
      app: app,
    );
    return loginUser(email: email, password: password);
  }

  // Connexion : authentifie avec Firebase, puis récupère le token
  Future<UserCredential> loginUser({
    required String email,
    required String password,
  }) async {
    final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    // Envoyer le token FCM au backend après connexion
    try {
      final fcmToken = await PushOTPService.getFCMToken();
      if (fcmToken != null) {
        await PushOTPService.sendFCMTokenToBackend(fcmToken);
      }
    } catch (e) {
      print('Erreur envoi FCM token: $e');
      // Ne pas faire échouer la connexion pour une erreur de FCM
    }

    return credential;
  }

  // Gestion des utilisateurs bloqués
  Future<void> _handleUserBlocked(String message) async {
    try {
      // Déconnexion Firebase
      await FirebaseAuth.instance.signOut();

      // Nettoyage SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();

      // Nettoyage du rôle
      clearRole();

      // Affichage du dialogue de blocage
      BlockedUserService.showBlockedDialog(message);
    } catch (e) {
      print('Erreur lors de la déconnexion: $e');
    }
  }

  // Vérification du statut de blocage au démarrage
  Future<bool> checkUserBlockedStatus() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final idToken = await user.getIdToken();
      await _dio.get(
        '/users/me',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return false; // Si pas d'erreur, utilisateur non bloqué
    } catch (e) {
      if (e is DioException && e.response?.statusCode == 403) {
        final data = e.response?.data;
        if (data is Map && data['blocked'] == true) {
          return true; // Utilisateur bloqué
        }
      }
      return false;
    }
  }
}
