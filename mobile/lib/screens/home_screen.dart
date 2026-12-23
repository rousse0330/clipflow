import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/clip_models.dart';
import '../services/api_client.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'clip_editor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.apiClient,
    required this.storageService,
    required this.settings,
    required this.onClipsSubmitted,
    required this.onOpenSettings,
  });

  final ClipFlowApiClient apiClient;
  final StorageService storageService;
  final AppSettings settings;
  final ValueChanged<List<ClipJob>> onClipsSubmitted;
  final VoidCallback onOpenSettings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _urlController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;
  String? _detectedVideoId;
  List<RecentVideoEntry> _recentVideos = const [];

  @override
  void initState() {
    super.initState();
    _loadRecents();
    _urlController.addListener(_onUrlChanged);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadRecents() async {
    final recents = await widget.storageService.loadRecentVideos();
    if (mounted) {
      setState(() => _recentVideos = recents);
    }
  }

  void _onUrlChanged() {
    final vid = extractYouTubeVideoId(_urlController.text);
    if (vid != _detectedVideoId || _errorMessage != null) {
      setState(() {
        _detectedVideoId = vid;
        if (vid != null) _errorMessage = null;
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El portapapeles está vacío.')),
      );
      return;
    }
    _urlController.text = text;
    _urlController.selection = TextSelection.fromPosition(
      TextPosition(offset: _urlController.text.length),
    );
  }

  Future<void> _analyzeUrl([String? overrideUrl]) async {
    final raw = (overrideUrl ?? _urlController.text).trim();
    if (overrideUrl != null) {
      _urlController.text = overrideUrl;
    }
    final videoId = extractYouTubeVideoId(raw);
    if (videoId == null) {
      setState(() {
        _errorMessage = 'Pega un enlace válido de YouTube (watch, shorts o youtu.be).';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final info = await widget.apiClient.fetchVideoInfo(raw);
      final updatedRecents = await widget.storageService.addRecentVideo(info);
      if (!mounted) return;
      setState(() => _recentVideos = updatedRecents);

      final createdJobs = await Navigator.of(context).push<List<ClipJob>>(
        MaterialPageRoute(
          builder: (_) => ClipEditorScreen(
            videoInfo: info,
            apiClient: widget.apiClient,
            defaultAspectRatio: widget.settings.defaultAspectRatio,
            defaultQuality: widget.settings.defaultQuality,
          ),
        ),
      );

      if (createdJobs != null && createdJobs.isNotEmpty) {
        widget.onClipsSubmitted(createdJobs);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.message);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.content_cut_rounded, color: Colors.white, size: 17),
            ),
            const SizedBox(width: 10),
            const Text('ClipFlow'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Configurar servidor',
            onPressed: widget.onOpenSettings,
            icon: const Icon(Icons.dns_outlined, size: 22),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            const Text(
              'Recorta clips de YouTube\nlistos para compartir',
              style: TextStyle(
                fontSize: 26,
                height: 1.18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Pega el enlace, elige el momento exacto y expórtalo en 9:16 vertical, 16:9 original o 1:1 cuadrado.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _analyzeUrl(),
                    decoration: InputDecoration(
                      labelText: 'Enlace del video',
                      hintText: 'https://youtu.be/...',
                      prefixIcon: const Icon(Icons.link_rounded, color: AppColors.inkMuted),
                      suffixIcon: _urlController.text.isEmpty
                          ? IconButton(
                              tooltip: 'Pegar',
                              onPressed: _pasteFromClipboard,
                              icon: const Icon(Icons.content_paste_rounded, size: 20),
                            )
                          : IconButton(
                              tooltip: 'Limpiar',
                              onPressed: () {
                                _urlController.clear();
                                setState(() {
                                  _detectedVideoId = null;
                                  _errorMessage = null;
                                });
                              },
                              icon: const Icon(Icons.close_rounded, size: 20),
                            ),
                    ),
                  ),
                  if (_detectedVideoId != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              'https://i.ytimg.com/vi/$_detectedVideoId/hqdefault.jpg',
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                color: AppColors.surfaceElevated,
                                child: const Icon(Icons.videocam_outlined, color: AppColors.inkMuted),
                              ),
                            ),
                            Positioned(
                              left: 10,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_circle_rounded, size: 13, color: AppColors.success),
                                    SizedBox(width: 5),
                                    Text(
                                      'Enlace detectado',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.errorSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.error),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(fontSize: 13, color: AppColors.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _isLoading ? null : () => _analyzeUrl(),
                    icon: _isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.arrow_forward_rounded, size: 20),
                    label: Text(_isLoading ? 'Analizando video...' : 'Abrir en editor de clips'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: const [
                Expanded(
                  child: _FeatureTile(
                    icon: Icons.smartphone_rounded,
                    title: 'Formato 9:16',
                    subtitle: 'Fondo difuminado o recorte',
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: _FeatureTile(
                    icon: Icons.layers_outlined,
                    title: 'Varios clips',
                    subtitle: 'Cola por lote en un toque',
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: _FeatureTile(
                    icon: Icons.ios_share_rounded,
                    title: 'MP4 listo',
                    subtitle: 'Galería y compartir',
                  ),
                ),
              ],
            ),
            if (_recentVideos.isNotEmpty) ...[
              const SizedBox(height: 26),
              const Text(
                'Recientes',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 10),
              ..._recentVideos.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _isLoading ? null : () => _analyzeUrl(entry.url),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 92,
                                height: 52,
                                child: Image.network(
                                  entry.thumbnailUrl ??
                                      'https://i.ytimg.com/vi/${entry.videoId}/hqdefault.jpg',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    color: AppColors.surfaceElevated,
                                    child: const Icon(Icons.play_arrow_rounded, size: 22),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${entry.channel} · ${formatDuration(entry.durationSeconds)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.verified_user_outlined, size: 18, color: AppColors.inkSecondary),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Usa ClipFlow únicamente con contenido propio o autorizado por el creador.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.inkSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: AppColors.accent),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 2,
            style: const TextStyle(
              fontSize: 11,
              height: 1.25,
              color: AppColors.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
