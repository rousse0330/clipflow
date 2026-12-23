import 'package:material_ui/material_ui.dart';

import '../models/clip_models.dart';
import '../theme/app_theme.dart';

class RangeTimeline extends StatelessWidget {
  const RangeTimeline({
    super.key,
    required this.totalDuration,
    required this.startSeconds,
    required this.endSeconds,
    required this.onChanged,
  });

  final double totalDuration;
  final double startSeconds;
  final double endSeconds;
  final void Function(double start, double end) onChanged;

  double get _safeTotal => totalDuration <= 1 ? 1 : totalDuration;

  void _nudgeStart(double delta) {
    final nextStart = (startSeconds + delta).clamp(0.0, endSeconds - 1.0);
    onChanged(nextStart, endSeconds);
  }

  void _nudgeEnd(double delta) {
    final nextEnd = (endSeconds + delta).clamp(startSeconds + 1.0, _safeTotal);
    onChanged(startSeconds, nextEnd);
  }

  Future<void> _editTimestamp(BuildContext context, {required bool isStart}) async {
    final initial = formatDuration(isStart ? startSeconds : endSeconds);
    final controller = TextEditingController(text: initial);
    String? errorText;

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: AppColors.border),
              ),
              title: Text(isStart ? 'Tiempo inicial' : 'Tiempo final'),
              content: TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.datetime,
                decoration: InputDecoration(
                  hintText: 'MM:SS o HH:MM:SS',
                  helperText: 'Duración total: ${formatDuration(_safeTotal)}',
                  errorText: errorText,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(96, 42)),
                  onPressed: () {
                    final parsed = parseTimestamp(controller.text);
                    if (parsed == null) {
                      setLocal(() => errorText = 'Usa formato MM:SS o HH:MM:SS');
                      return;
                    }
                    if (isStart && (parsed < 0 || parsed >= endSeconds - 0.5)) {
                      setLocal(() => errorText = 'Debe ser menor al tiempo final');
                      return;
                    }
                    if (!isStart && (parsed <= startSeconds + 0.5 || parsed > _safeTotal)) {
                      setLocal(
                        () => errorText =
                            'Debe estar entre ${formatDuration(startSeconds + 1)} y ${formatDuration(_safeTotal)}',
                      );
                      return;
                    }
                    Navigator.of(ctx).pop(parsed);
                  },
                  child: const Text('Aplicar'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      if (isStart) {
        onChanged(result, endSeconds);
      } else {
        onChanged(startSeconds, result);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeStart = startSeconds.clamp(0.0, _safeTotal);
    final safeEnd = endSeconds.clamp(safeStart + 0.5 > _safeTotal ? 0.0 : safeStart + 0.5, _safeTotal);
    final clipDuration = (safeEnd - safeStart).clamp(0.0, _safeTotal);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _TimeChip(
                  label: 'INICIO',
                  value: formatDuration(safeStart),
                  onTap: () => _editTimestamp(context, isStart: true),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Text(
                      'DURACIÓN',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatDuration(clipDuration),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TimeChip(
                  label: 'FIN',
                  value: formatDuration(safeEnd),
                  onTap: () => _editTimestamp(context, isStart: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Subtle studio timeline ruler bar
          SizedBox(
            height: 18,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(25, (i) {
                final major = i % 6 == 0;
                return Container(
                  width: major ? 2 : 1,
                  height: major ? 12 : 6,
                  color: major ? AppColors.inkMuted : AppColors.border,
                );
              }),
            ),
          ),
          RangeSlider(
            values: RangeValues(safeStart, safeEnd),
            min: 0,
            max: _safeTotal,
            onChanged: (values) {
              if (values.end - values.start < 1.0) return;
              onChanged(values.start, values.end);
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '00:00',
                style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
              ),
              Text(
                formatDuration(_safeTotal),
                style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _NudgeGroup(
                  label: 'Inicio',
                  onMinusFive: () => _nudgeStart(-5),
                  onMinusOne: () => _nudgeStart(-1),
                  onPlusOne: () => _nudgeStart(1),
                  onPlusFive: () => _nudgeStart(5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _NudgeGroup(
                  label: 'Fin',
                  onMinusFive: () => _nudgeEnd(-5),
                  onMinusOne: () => _nudgeEnd(-1),
                  onPlusOne: () => _nudgeEnd(1),
                  onPlusFive: () => _nudgeEnd(5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.edit_rounded, size: 12, color: AppColors.inkMuted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NudgeGroup extends StatelessWidget {
  const _NudgeGroup({
    required this.label,
    required this.onMinusFive,
    required this.onMinusOne,
    required this.onPlusOne,
    required this.onPlusFive,
  });

  final String label;
  final VoidCallback onMinusFive;
  final VoidCallback onMinusOne;
  final VoidCallback onPlusOne;
  final VoidCallback onPlusFive;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ajustar $label',
          style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            _MiniStepButton(text: '-5', onTap: onMinusFive),
            const SizedBox(width: 4),
            _MiniStepButton(text: '-1', onTap: onMinusOne),
            const SizedBox(width: 4),
            _MiniStepButton(text: '+1', onTap: onPlusOne),
            const SizedBox(width: 4),
            _MiniStepButton(text: '+5', onTap: onPlusFive),
          ],
        ),
      ],
    );
  }
}

class _MiniStepButton extends StatelessWidget {
  const _MiniStepButton({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
