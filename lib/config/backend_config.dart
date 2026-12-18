import 'package:flutter_dotenv/flutter_dotenv.dart';

String getBackendBaseUrl() {
  final baseUrl = dotenv.env['BACKEND_BASE_URL']?.trim();
  if (baseUrl == null || baseUrl.isEmpty) {
    throw StateError('BACKEND_BASE_URL est manquant dans le fichier .env.');
  }
  return baseUrl.replaceFirst(RegExp(r'/+$'), '');
}

String getApiBaseUrl() => '${getBackendBaseUrl()}/api';
