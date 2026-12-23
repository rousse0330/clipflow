import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/clip_models.dart';

class StorageService {
  static const String _keyServerUrl = 'clipflow_server_url';
  static const String _keyApiKey = 'clipflow_api_key';
  static const String _keyDefaultAspect = 'clipflow_default_aspect';
  static const String _keyDefaultQuality = 'clipflow_default_quality';
  static const String _keyRecentVideos = 'clipflow_recent_videos';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString(_keyServerUrl)?.trim();
    return AppSettings(
      serverUrl: (url != null && url.isNotEmpty) ? url : AppSettings.defaultServerUrl,
      apiKey: prefs.getString(_keyApiKey) ?? '',
      defaultAspectRatio: AspectRatioPreset.fromApi(prefs.getString(_keyDefaultAspect)),
      defaultQuality: QualityPreset.fromApi(prefs.getString(_keyDefaultQuality)),
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyServerUrl, normalizeServerUrl(settings.serverUrl));
    await prefs.setString(_keyApiKey, settings.apiKey.trim());
    await prefs.setString(_keyDefaultAspect, settings.defaultAspectRatio.apiValue);
    await prefs.setString(_keyDefaultQuality, settings.defaultQuality.apiValue);
  }

  Future<List<RecentVideoEntry>> loadRecentVideos() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyRecentVideos);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(RecentVideoEntry.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecentVideoEntry>> addRecentVideo(VideoInfo info) async {
    final existing = await loadRecentVideos();
    final entry = RecentVideoEntry(
      videoId: info.videoId,
      url: info.url,
      title: info.title,
      channel: info.channel,
      durationSeconds: info.durationSeconds,
      thumbnailUrl: info.thumbnailUrl,
    );
    final updated = [
      entry,
      ...existing.where((item) => item.videoId != info.videoId),
    ].take(8).toList();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyRecentVideos,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );
    return updated;
  }

  static String normalizeServerUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return AppSettings.defaultServerUrl;
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    return trimmed;
  }
}
