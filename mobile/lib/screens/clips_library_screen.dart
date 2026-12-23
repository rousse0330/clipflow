import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../models/clip_models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';

enum _ClipFilter { all, active, completed, failed }

class ClipsLibraryScreen extends StatefulWidget {
  const ClipsLibraryScreen({
    super.key,
    required this.clips,
    required this.isLoading,
    required this.errorMessage,
    required this.apiClient,
    required this.onRefresh,
    required this.onDelete,
  });

  final List<ClipJob> clips;
  final bool isLoading;
  final String? errorMessage;
  final ClipFlowApiClient apiClient;
  final Future<void> Function() onRefresh;
  final Future<void> Function(ClipJob job) onDelete;

  @override
  State<ClipsLibraryScreen> createState() => _ClipsLibraryScreenState();
}

class _ClipsLibraryScreenState extends State<ClipsLibraryScreen> {
  _ClipFilter _filter = _ClipFilter.all;
  final Set<String> _busyIds = {};

  List<ClipJob> get _filteredClips {
    return switch (_filter) {
      _ClipFilter.all => widget.clips,
      _ClipFilter.active => widget.clips.where((c) => c.status.isActive).toList(),
      _ClipFilter.completed =>
        widget.clips.where((c) => c.status == ClipStatus.completed).toList(),
      _ClipFilter.failed =>
        widget.clips.where((c) => c.status == ClipStatus.failed).toList(),
    };
  }

  Future<void> _saveToGallery(ClipJob job) async {
    setState(() => _busyIds.add(job.id));
    try {
      final hasAccess = await Gal.hasPermission(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Permiso de galería denegado.')),
          );
          return;
        }
      }
      final file = await widget.apiClient.downloadClipToTemp(job);
      await Gal.putVideo(file.path, album: 'ClipFlow');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clip guardado en tu galería (álbum ClipFlow).')),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar en galería: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(job.id));
    }
  }

  Future<void> _shareClip(ClipJob job) async {
    setState(() => _busyIds.add(job.id));
    try {
      final file = await widget.apiClient.downloadClipToTemp(job);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'video/mp4')],
          text: job.title,
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo compartir el clip: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(job.id));
    }
  }

  void _openPlayer(ClipJob job) {
    final mediaUrl = widget.apiClient.resolveMediaUrl(
      job.previewPath ?? '/api/clips/${job.id}/preview',
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _ClipPlayerSheet(
        job: job,
        mediaUrl: mediaUrl,
        onSave: () => _saveToGallery(job),
        onShare: () => _shareClip(job),
      ),
    );
  }

  Future<void> _confirmDelete(ClipJob job) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Eliminar clip'),
        content: Text('¿Deseas eliminar "${job.title}" del servidor?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              minimumSize: const Size(92, 42),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.onDelete(job);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredClips;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis clips'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _FilterPill(
                  label: 'Todos (${widget.clips.length})',
                  selected: _filter == _ClipFilter.all,
                  onTap: () => setState(() => _filter = _ClipFilter.all),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Procesando',
                  selected: _filter == _ClipFilter.active,
                  onTap: () => setState(() => _filter = _ClipFilter.active),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Listos',
                  selected: _filter == _ClipFilter.completed,
                  onTap: () => setState(() => _filter = _ClipFilter.completed),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Error',
                  selected: _filter == _ClipFilter.failed,
                  onTap: () => setState(() => _filter = _ClipFilter.failed),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: _buildBody(items),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(List<ClipJob> items) {
    if (widget.isLoading && widget.clips.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (widget.errorMessage != null && widget.clips.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          const Icon(Icons.cloud_off_rounded, size: 46, color: AppColors.inkMuted),
          const SizedBox(height: 14),
          const Text(
            'Sin conexión al servidor',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            widget.errorMessage!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Reintentar'),
          ),
        ],
      );
    }

    if (items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: const [
          SizedBox(height: 80),
          Icon(Icons.video_library_outlined, size: 48, color: AppColors.inkMuted),
          SizedBox(height: 14),
          Text(
            'Aún no hay clips aquí',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 6),
          Text(
            'Pega un enlace de YouTube en la pestaña Crear para generar tu primer clip.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.inkSecondary),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final job = items[index];
        final isBusy = _busyIds.contains(job.id);
        return _ClipCard(
          job: job,
          isBusy: isBusy,
          onPlay: job.status == ClipStatus.completed ? () => _openPlayer(job) : null,
          onSave: job.status == ClipStatus.completed ? () => _saveToGallery(job) : null,
          onShare: job.status == ClipStatus.completed ? () => _shareClip(job) : null,
          onDelete: () => _confirmDelete(job),
        );
      },
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.accentSoft,
      backgroundColor: AppColors.surface,
      side: BorderSide(color: selected ? AppColors.accent : AppColors.border),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? AppColors.ink : AppColors.inkSecondary,
      ),
    );
  }
}

class _ClipCard extends StatelessWidget {
  const _ClipCard({
    required this.job,
    required this.isBusy,
    this.onPlay,
    this.onSave,
    this.onShare,
    required this.onDelete,
  });

  final ClipJob job;
  final bool isBusy;
  final VoidCallback? onPlay;
  final VoidCallback? onSave;
  final VoidCallback? onShare;
  final VoidCallback onDelete;

  Color get _statusColor => switch (job.status) {
        ClipStatus.completed => AppColors.success,
        ClipStatus.failed => AppColors.error,
        _ => AppColors.warning,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: onPlay,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 100,
                    height: 62,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          job.thumbnailUrl ??
                              'https://i.ytimg.com/vi/${job.videoId}/hqdefault.jpg',
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: AppColors.surfaceElevated,
                            child: const Icon(Icons.movie_outlined, color: AppColors.inkMuted),
                          ),
                        ),
                        if (job.status == ClipStatus.completed)
                          Container(
                            color: Colors.black.withValues(alpha: 0.32),
                            child: const Icon(Icons.play_circle_fill_rounded,
                                color: Colors.white, size: 30),
                          ),
                      ],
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
                      job.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${formatDuration(job.startSeconds)}–${formatDuration(job.endSeconds)} · ${job.aspectRatio.ratioLabel} · ${job.quality.apiValue}',
                      style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            job.status == ClipStatus.completed
                                ? 'Listo · ${formatBytes(job.fileSizeBytes)}'
                                : job.statusMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (job.status.isActive) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: job.progress > 0 ? job.progress / 100.0 : null,
                backgroundColor: AppColors.surfaceElevated,
                color: AppColors.accent,
                minHeight: 5,
              ),
            ),
          ],
          if (job.status == ClipStatus.failed && job.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              job.errorMessage!,
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (job.status == ClipStatus.completed) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isBusy ? null : onSave,
                    icon: isBusy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 17),
                    label: const Text('Galería'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isBusy ? null : onShare,
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    label: const Text('Compartir'),
                  ),
                ),
                const SizedBox(width: 6),
              ] else
                const Spacer(),
              IconButton(
                tooltip: 'Eliminar',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.inkMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClipPlayerSheet extends StatefulWidget {
  const _ClipPlayerSheet({
    required this.job,
    required this.mediaUrl,
    required this.onSave,
    required this.onShare,
  });

  final ClipJob job;
  final String mediaUrl;
  final VoidCallback onSave;
  final VoidCallback onShare;

  @override
  State<_ClipPlayerSheet> createState() => _ClipPlayerSheetState();
}

class _ClipPlayerSheetState extends State<_ClipPlayerSheet> {
  late final VideoPlayerController _controller;
  bool _initialized = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.mediaUrl))
      ..initialize().then((_) {
        if (!mounted) return;
        _controller.setLooping(true);
        _controller.play();
        setState(() => _initialized = true);
      }).catchError((Object e) {
        if (mounted) setState(() => _loadError = 'No se pudo reproducir el video: $e');
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.job.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                color: Colors.black,
                constraints: const BoxConstraints(maxHeight: 420),
                child: _loadError != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_loadError!, style: const TextStyle(color: AppColors.error)),
                      )
                    : !_initialized
                        ? const SizedBox(
                            height: 220,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : GestureDetector(
                            onTap: () {
                              setState(() {
                                _controller.value.isPlaying
                                    ? _controller.pause()
                                    : _controller.play();
                              });
                            },
                            child: AspectRatio(
                              aspectRatio: _controller.value.aspectRatio,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  VideoPlayer(_controller),
                                  if (!_controller.value.isPlaying)
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.6),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.play_arrow_rounded,
                                          size: 36, color: Colors.white),
                                    ),
                                ],
                              ),
                            ),
                          ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onSave();
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Guardar en galería'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onShare();
                    },
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('Compartir'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
