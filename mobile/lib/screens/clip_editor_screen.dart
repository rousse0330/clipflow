import 'package:material_ui/material_ui.dart';

import '../models/clip_models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/aspect_ratio_selector.dart';
import '../widgets/range_timeline.dart';
import '../widgets/youtube_embed_preview.dart';

class ClipEditorScreen extends StatefulWidget {
  const ClipEditorScreen({
    super.key,
    required this.videoInfo,
    required this.apiClient,
    required this.defaultAspectRatio,
    required this.defaultQuality,
  });

  final VideoInfo videoInfo;
  final ClipFlowApiClient apiClient;
  final AspectRatioPreset defaultAspectRatio;
  final QualityPreset defaultQuality;

  @override
  State<ClipEditorScreen> createState() => _ClipEditorScreenState();
}

class _ClipEditorScreenState extends State<ClipEditorScreen> {
  final TextEditingController _titleController = TextEditingController();
  late double _startSeconds;
  late double _endSeconds;
  late AspectRatioPreset _aspectRatio;
  late QualityPreset _quality;
  bool _rightsConfirmed = true;
  bool _submitting = false;
  final List<DraftClipSegment> _queue = [];

  @override
  void initState() {
    super.initState();
    _startSeconds = 0;
    _endSeconds = widget.videoInfo.durationSeconds < 30
        ? widget.videoInfo.durationSeconds
        : 30;
    _aspectRatio = widget.defaultAspectRatio;
    _quality = widget.defaultQuality;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  DraftClipSegment _buildCurrentDraft() {
    final cleanTitle = _titleController.text.trim();
    final fallbackTitle =
        '${widget.videoInfo.title.split(' ').take(4).join(' ')} (${formatDuration(_startSeconds)})';
    return DraftClipSegment(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: cleanTitle.isEmpty ? fallbackTitle : cleanTitle,
      startSeconds: double.parse(_startSeconds.toStringAsFixed(1)),
      endSeconds: double.parse(_endSeconds.toStringAsFixed(1)),
      aspectRatio: _aspectRatio,
      quality: _quality,
    );
  }

  void _addCurrentToQueue() {
    if (_endSeconds - _startSeconds < 1.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El clip debe durar al menos 1 segundo.')),
      );
      return;
    }
    final draft = _buildCurrentDraft();
    setState(() {
      _queue.add(draft);
      _titleController.clear();
      // Move window forward slightly for rapid multi-clip creation.
      final total = widget.videoInfo.durationSeconds;
      if (_endSeconds + 1 < total) {
        final nextStart = _endSeconds;
        final nextEnd = (nextStart + 30).clamp(nextStart + 1, total);
        _startSeconds = nextStart;
        _endSeconds = nextEnd;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Agregado a la cola (${_queue.length} en total).'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_rightsConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Confirma que tienes permiso para recortar este contenido.'),
        ),
      );
      return;
    }

    final segments = _queue.isNotEmpty ? _queue : [_buildCurrentDraft()];
    setState(() => _submitting = true);

    try {
      final jobs = segments.length == 1
          ? [
              await widget.apiClient.createClip(
                url: widget.videoInfo.url,
                segment: segments.first,
                rightsConfirmed: _rightsConfirmed,
              ),
            ]
          : await widget.apiClient.createBatch(
              url: widget.videoInfo.url,
              segments: segments,
              rightsConfirmed: _rightsConfirmed,
            );
      if (!mounted) return;
      Navigator.of(context).pop(jobs);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.videoInfo;
    final primaryLabel = _queue.isEmpty
        ? 'Crear clip (${formatDuration(_endSeconds - _startSeconds)})'
        : 'Procesar ${_queue.length} ${_queue.length == 1 ? 'clip' : 'clips'}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Editor de clip'),
        actions: [
          if (_queue.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Cola: ${_queue.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
        children: [
          YouTubeEmbedPreview(
            videoId: info.videoId,
            thumbnailUrl: info.thumbnailUrl,
            durationSeconds: info.durationSeconds,
            startSeconds: _startSeconds,
          ),
          const SizedBox(height: 12),
          Text(
            info.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${info.channel} · ${formatDuration(info.durationSeconds)}',
            style: const TextStyle(fontSize: 13, color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 18),
          RangeTimeline(
            totalDuration: info.durationSeconds,
            startSeconds: _startSeconds,
            endSeconds: _endSeconds,
            onChanged: (start, end) {
              setState(() {
                _startSeconds = start;
                _endSeconds = end;
              });
            },
          ),
          if (info.chapters.isNotEmpty) ...[
            const SizedBox(height: 18),
            const _SectionLabel('Capítulos del video'),
            const SizedBox(height: 8),
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: info.chapters.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final ch = info.chapters[idx];
                  final active = (_startSeconds - ch.startSeconds).abs() < 1.5 &&
                      (_endSeconds - ch.endSeconds).abs() < 1.5;
                  return ActionChip(
                    backgroundColor:
                        active ? AppColors.accentSoft : AppColors.surfaceElevated,
                    side: BorderSide(
                      color: active ? AppColors.accent : AppColors.border,
                    ),
                    label: Text(
                      '${formatDuration(ch.startSeconds)} · ${ch.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: active ? AppColors.ink : AppColors.inkSecondary,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _startSeconds = ch.startSeconds;
                        _endSeconds = ch.endSeconds;
                        _titleController.text = ch.title;
                      });
                    },
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 20),
          const _SectionLabel('Nombre del clip (opcional)'),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Ej. Mejor momento del podcast',
              prefixIcon: Icon(Icons.title_rounded, color: AppColors.inkMuted),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Formato de salida'),
          const SizedBox(height: 8),
          AspectRatioSelector(
            selected: _aspectRatio,
            onChanged: (preset) => setState(() => _aspectRatio = preset),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Calidad'),
          const SizedBox(height: 8),
          SegmentedButton<QualityPreset>(
            segments: QualityPreset.values
                .map(
                  (q) => ButtonSegment(
                    value: q,
                    label: Text('${q.apiValue} · ${q.label}'),
                  ),
                )
                .toList(),
            selected: {_quality},
            onSelectionChanged: (values) => setState(() => _quality = values.first),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return AppColors.accentSoft;
                }
                return AppColors.surfaceElevated;
              }),
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return AppColors.ink;
                }
                return AppColors.inkSecondary;
              }),
              side: WidgetStateProperty.resolveWith((states) {
                return BorderSide(
                  color: states.contains(WidgetState.selected)
                      ? AppColors.accent
                      : AppColors.border,
                );
              }),
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _submitting ? null : _addCurrentToQueue,
            icon: const Icon(Icons.playlist_add_rounded, size: 20),
            label: const Text('Agregar este segmento a la cola'),
          ),
          if (_queue.isNotEmpty) ...[
            const SizedBox(height: 16),
            _SectionLabel('Cola de clips (${_queue.length})'),
            const SizedBox(height: 8),
            ..._queue.asMap().entries.map((entry) {
              final i = entry.key;
              final seg = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              seg.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${formatDuration(seg.startSeconds)} → ${formatDuration(seg.endSeconds)} · ${seg.aspectRatio.ratioLabel} · ${seg.quality.apiValue}',
                              style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Quitar',
                        onPressed: () => setState(() => _queue.removeAt(i)),
                        icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.inkMuted),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _rightsConfirmed,
            onChanged: (val) => setState(() => _rightsConfirmed = val ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: AppColors.accent,
            title: const Text(
              'Confirmo que tengo derechos o autorización para recortar este video.',
              style: TextStyle(fontSize: 12.5, color: AppColors.inkSecondary),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: FilledButton.icon(
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : const Icon(Icons.content_cut_rounded, size: 20),
            label: Text(_submitting ? 'Enviando...' : primaryLabel),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
    );
  }
}
