import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

enum AspectRatioPreset {
  verticalBlur('vertical_blur', 'Vertical Difuminado', '9:16', 'TikTok / Reels'),
  verticalCrop('vertical_crop', 'Vertical Recorte', '9:16', 'Llenar pantalla'),
  original('original', 'Original', '16:9', 'YouTube / Horizontal'),
  square('square', 'Cuadrado', '1:1', 'Feed / Social');

  const AspectRatioPreset(this.apiValue, this.label, this.ratioLabel, this.subtitle);

  final String apiValue;
  final String label;
  final String ratioLabel;
  final String subtitle;

  static AspectRatioPreset fromApi(String? value) {
    return AspectRatioPreset.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => AspectRatioPreset.verticalBlur,
    );
  }
}

enum QualityPreset {
  q480('480p', 'Ligera'),
  q720('720p', 'HD'),
  q1080('1080p', 'Full HD');

  const QualityPreset(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static QualityPreset fromApi(String? value) {
    return QualityPreset.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => QualityPreset.q720,
    );
  }
}

enum ClipStatus {
  queued('queued', 'En cola'),
  downloading('downloading', 'Descargando'),
  processing('processing', 'Recortando'),
  completed('completed', 'Listo'),
  failed('failed', 'Error');

  const ClipStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get isActive =>
      this == ClipStatus.queued ||
      this == ClipStatus.downloading ||
      this == ClipStatus.processing;

  static ClipStatus fromApi(String? value) {
    return ClipStatus.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => ClipStatus.queued,
    );
  }
}

class ChapterInfo {
  const ChapterInfo({
    required this.title,
    required this.startSeconds,
    required this.endSeconds,
  });

  final String title;
  final double startSeconds;
  final double endSeconds;

  factory ChapterInfo.fromJson(Map<String, dynamic> json) {
    return ChapterInfo(
      title: (json['title'] as String?) ?? 'Capítulo',
      startSeconds: (json['start_seconds'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end_seconds'] as num?)?.toDouble() ?? 0,
    );
  }
}

class VideoInfo {
  const VideoInfo({
    required this.videoId,
    required this.url,
    required this.title,
    required this.channel,
    required this.durationSeconds,
    this.thumbnailUrl,
    this.chapters = const [],
    this.availableQualities = const ['480p', '720p', '1080p'],
  });

  final String videoId;
  final String url;
  final String title;
  final String channel;
  final double durationSeconds;
  final String? thumbnailUrl;
  final List<ChapterInfo> chapters;
  final List<String> availableQualities;

  factory VideoInfo.fromJson(Map<String, dynamic> json) {
    final chaptersRaw = (json['chapters'] as List<dynamic>?) ?? const [];
    final qualitiesRaw = (json['available_qualities'] as List<dynamic>?) ?? const [];
    return VideoInfo(
      videoId: (json['video_id'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Video de YouTube',
      channel: (json['channel'] as String?) ?? 'Canal de YouTube',
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 0,
      thumbnailUrl: json['thumbnail_url'] as String?,
      chapters: chaptersRaw
          .whereType<Map<String, dynamic>>()
          .map(ChapterInfo.fromJson)
          .toList(),
      availableQualities: qualitiesRaw.map((e) => e.toString()).toList(),
    );
  }
}

class DraftClipSegment {
  const DraftClipSegment({
    required this.id,
    required this.title,
    required this.startSeconds,
    required this.endSeconds,
    required this.aspectRatio,
    required this.quality,
  });

  final String id;
  final String title;
  final double startSeconds;
  final double endSeconds;
  final AspectRatioPreset aspectRatio;
  final QualityPreset quality;

  double get durationSeconds => (endSeconds - startSeconds).clamp(0, double.infinity);

  Map<String, dynamic> toJson() => {
        'title': title.trim().isEmpty ? null : title.trim(),
        'start_seconds': startSeconds,
        'end_seconds': endSeconds,
        'aspect_ratio': aspectRatio.apiValue,
        'quality': quality.apiValue,
      };
}

class ClipJob {
  const ClipJob({
    required this.id,
    required this.videoId,
    required this.url,
    required this.title,
    required this.startSeconds,
    required this.endSeconds,
    required this.durationSeconds,
    required this.aspectRatio,
    required this.quality,
    required this.status,
    required this.progress,
    required this.statusMessage,
    this.errorMessage,
    this.fileSizeBytes,
    this.thumbnailUrl,
    this.downloadPath,
    this.previewPath,
    required this.createdAt,
  });

  final String id;
  final String videoId;
  final String url;
  final String title;
  final double startSeconds;
  final double endSeconds;
  final double durationSeconds;
  final AspectRatioPreset aspectRatio;
  final QualityPreset quality;
  final ClipStatus status;
  final double progress;
  final String statusMessage;
  final String? errorMessage;
  final int? fileSizeBytes;
  final String? thumbnailUrl;
  final String? downloadPath;
  final String? previewPath;
  final DateTime createdAt;

  factory ClipJob.fromJson(Map<String, dynamic> json) {
    return ClipJob(
      id: (json['id'] as String?) ?? '',
      videoId: (json['video_id'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Clip',
      startSeconds: (json['start_seconds'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end_seconds'] as num?)?.toDouble() ?? 0,
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 0,
      aspectRatio: AspectRatioPreset.fromApi(json['aspect_ratio'] as String?),
      quality: QualityPreset.fromApi(json['quality'] as String?),
      status: ClipStatus.fromApi(json['status'] as String?),
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      statusMessage: (json['status_message'] as String?) ?? '',
      errorMessage: json['error_message'] as String?,
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt(),
      thumbnailUrl: json['thumbnail_url'] as String?,
      downloadPath: json['download_url'] as String?,
      previewPath: json['preview_url'] as String?,
      createdAt: DateTime.tryParse((json['created_at'] as String?) ?? '') ?? DateTime.now(),
    );
  }
}

class HealthInfo {
  const HealthInfo({
    required this.status,
    required this.ffmpegAvailable,
    this.ffmpegVersion,
    required this.ytDlpAvailable,
    this.ytDlpVersion,
    required this.maxClipSeconds,
    required this.authRequired,
  });

  final String status;
  final bool ffmpegAvailable;
  final String? ffmpegVersion;
  final bool ytDlpAvailable;
  final String? ytDlpVersion;
  final int maxClipSeconds;
  final bool authRequired;

  bool get isReady => status == 'ok' && ffmpegAvailable && ytDlpAvailable;

  factory HealthInfo.fromJson(Map<String, dynamic> json) {
    return HealthInfo(
      status: (json['status'] as String?) ?? 'unknown',
      ffmpegAvailable: (json['ffmpeg_available'] as bool?) ?? false,
      ffmpegVersion: json['ffmpeg_version'] as String?,
      ytDlpAvailable: (json['yt_dlp_available'] as bool?) ?? false,
      ytDlpVersion: json['yt_dlp_version'] as String?,
      maxClipSeconds: (json['max_clip_seconds'] as num?)?.toInt() ?? 600,
      authRequired: (json['auth_required'] as bool?) ?? false,
    );
  }
}

class AppSettings {
  const AppSettings({
    required this.serverUrl,
    this.apiKey = '',
    this.defaultAspectRatio = AspectRatioPreset.verticalBlur,
    this.defaultQuality = QualityPreset.q720,
  });

  final String serverUrl;
  final String apiKey;
  final AspectRatioPreset defaultAspectRatio;
  final QualityPreset defaultQuality;

  static String get defaultServerUrl {
    if (!kIsWeb && Platform.isAndroid) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  AppSettings copyWith({
    String? serverUrl,
    String? apiKey,
    AspectRatioPreset? defaultAspectRatio,
    QualityPreset? defaultQuality,
  }) {
    return AppSettings(
      serverUrl: serverUrl ?? this.serverUrl,
      apiKey: apiKey ?? this.apiKey,
      defaultAspectRatio: defaultAspectRatio ?? this.defaultAspectRatio,
      defaultQuality: defaultQuality ?? this.defaultQuality,
    );
  }
}

class RecentVideoEntry {
  const RecentVideoEntry({
    required this.videoId,
    required this.url,
    required this.title,
    required this.channel,
    required this.durationSeconds,
    this.thumbnailUrl,
  });

  final String videoId;
  final String url;
  final String title;
  final String channel;
  final double durationSeconds;
  final String? thumbnailUrl;

  Map<String, dynamic> toJson() => {
        'video_id': videoId,
        'url': url,
        'title': title,
        'channel': channel,
        'duration_seconds': durationSeconds,
        'thumbnail_url': thumbnailUrl,
      };

  factory RecentVideoEntry.fromJson(Map<String, dynamic> json) {
    return RecentVideoEntry(
      videoId: (json['video_id'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Video de YouTube',
      channel: (json['channel'] as String?) ?? '',
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 0,
      thumbnailUrl: json['thumbnail_url'] as String?,
    );
  }
}

String formatDuration(double totalSeconds) {
  final safe = totalSeconds.isFinite && totalSeconds > 0 ? totalSeconds.round() : 0;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final seconds = safe % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

double? parseTimestamp(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parts = trimmed.split(':');
  if (parts.length == 1) {
    final val = double.tryParse(parts[0]);
    return (val != null && val >= 0) ? val : null;
  }
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = double.tryParse(parts[1]);
    if (m == null || s == null || m < 0 || s < 0 || s >= 60) return null;
    return m * 60 + s;
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = double.tryParse(parts[2]);
    if (h == null || m == null || s == null || h < 0 || m < 0 || m >= 60 || s < 0 || s >= 60) {
      return null;
    }
    return h * 3600 + m * 60 + s;
  }
  return null;
}

String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '—';
  const mb = 1024 * 1024;
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).round()} KB';
}

final RegExp _videoIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');
const Set<String> _allowedHosts = {
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
  'youtu.be',
  'www.youtu.be',
};

String? extractYouTubeVideoId(String raw) {
  var cleaned = raw.trim();
  if (cleaned.isEmpty) return null;
  if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
    cleaned = 'https://$cleaned';
  }
  final uri = Uri.tryParse(cleaned);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (!_allowedHosts.contains(host)) return null;

  String? candidate;
  if (host == 'youtu.be' || host == 'www.youtu.be') {
    candidate = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
  } else if (uri.path == '/watch') {
    candidate = uri.queryParameters['v'];
  } else if (uri.pathSegments.length >= 2 &&
      const {'shorts', 'live', 'embed', 'v'}.contains(uri.pathSegments.first)) {
    candidate = uri.pathSegments[1];
  }

  if (candidate != null && _videoIdRegex.hasMatch(candidate)) {
    return candidate;
  }
  return null;
}
