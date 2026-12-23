import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/clip_models.dart';
import 'storage_service.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ClipFlowApiClient {
  ClipFlowApiClient(this.settings, {http.Client? client})
      : _client = client ?? http.Client();

  AppSettings settings;
  final http.Client _client;

  String get _baseUrl => StorageService.normalizeServerUrl(settings.serverUrl);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (settings.apiKey.trim().isNotEmpty) 'X-API-Key': settings.apiKey.trim(),
      };

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  String resolveMediaUrl(String relativeOrAbsolute) {
    final base = relativeOrAbsolute.startsWith('http')
        ? relativeOrAbsolute
        : '$_baseUrl$relativeOrAbsolute';
    final key = settings.apiKey.trim();
    if (key.isEmpty) return base;
    final uri = Uri.parse(base);
    return uri.replace(queryParameters: {...uri.queryParameters, 'token': key}).toString();
  }

  Future<HealthInfo> checkHealth() async {
    final res = await _send(() => _client.get(_uri('/health'), headers: _headers));
    final body = _decodeJsonMap(res);
    return HealthInfo.fromJson(body);
  }

  Future<VideoInfo> fetchVideoInfo(String url) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/info'),
        headers: _headers,
        body: jsonEncode({'url': url.trim()}),
      ),
      timeout: const Duration(seconds: 50),
    );
    return VideoInfo.fromJson(_decodeJsonMap(res));
  }

  Future<ClipJob> createClip({
    required String url,
    required DraftClipSegment segment,
    bool rightsConfirmed = true,
  }) async {
    final payload = {
      'url': url.trim(),
      'rights_confirmed': rightsConfirmed,
      ...segment.toJson(),
    };
    final res = await _send(
      () => _client.post(
        _uri('/api/clips'),
        headers: _headers,
        body: jsonEncode(payload),
      ),
    );
    return ClipJob.fromJson(_decodeJsonMap(res));
  }

  Future<List<ClipJob>> createBatch({
    required String url,
    required List<DraftClipSegment> segments,
    bool rightsConfirmed = true,
  }) async {
    final payload = {
      'url': url.trim(),
      'rights_confirmed': rightsConfirmed,
      'clips': segments.map((s) => s.toJson()).toList(),
    };
    final res = await _send(
      () => _client.post(
        _uri('/api/clips/batch'),
        headers: _headers,
        body: jsonEncode(payload),
      ),
    );
    final list = _decodeJsonList(res);
    return list
        .whereType<Map<String, dynamic>>()
        .map(ClipJob.fromJson)
        .toList();
  }

  Future<List<ClipJob>> listClips() async {
    final res = await _send(() => _client.get(_uri('/api/clips'), headers: _headers));
    final list = _decodeJsonList(res);
    return list
        .whereType<Map<String, dynamic>>()
        .map(ClipJob.fromJson)
        .toList();
  }

  Future<void> deleteClip(String jobId) async {
    await _send(() => _client.delete(_uri('/api/clips/$jobId'), headers: _headers));
  }

  Future<File> downloadClipToTemp(ClipJob job) async {
    final targetPath = job.downloadPath ?? '/api/clips/${job.id}/download';
    final res = await _send(
      () => _client.get(_uri(targetPath), headers: _headers),
      timeout: const Duration(minutes: 3),
    );
    final dir = await getTemporaryDirectory();
    final safeName = job.title
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final fileName = '${safeName.isEmpty ? 'clipflow' : safeName}_${job.id}.mp4';
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file;
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      final response = await request().timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw ApiException(
        _extractErrorMessage(response),
        statusCode: response.statusCode,
      );
    } on ApiException {
      rethrow;
    } on SocketException {
      throw const ApiException(
        'No se pudo conectar con el servidor. Verifica la URL en Ajustes.',
      );
    } on TimeoutException {
      throw const ApiException(
        'Tiempo de espera agotado. Revisa tu conexión o el estado del servidor.',
      );
    } catch (e) {
      throw ApiException('Error inesperado: $e');
    }
  }

  Map<String, dynamic> _decodeJsonMap(http.Response res) {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map<String, dynamic>) return decoded;
    throw const ApiException('Respuesta inválida del servidor.');
  }

  List<dynamic> _decodeJsonList(http.Response res) {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is List<dynamic>) return decoded;
    throw const ApiException('Respuesta inválida del servidor.');
  }

  String _extractErrorMessage(http.Response res) {
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {
      // Ignore parse failures and fall back to status text.
    }
    return 'Error del servidor (${res.statusCode}).';
  }
}
