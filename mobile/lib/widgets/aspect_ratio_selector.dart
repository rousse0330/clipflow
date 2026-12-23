import 'package:material_ui/material_ui.dart';

import '../models/clip_models.dart';
import '../theme/app_theme.dart';

class AspectRatioSelector extends StatelessWidget {
  const AspectRatioSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final AspectRatioPreset selected;
  final ValueChanged<AspectRatioPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 2.15,
      children: AspectRatioPreset.values.map((preset) {
        final isSelected = preset == selected;
        return Material(
          color: isSelected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onChanged(preset),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSelected ? AppColors.accent : AppColors.border,
                  width: isSelected ? 1.4 : 1,
                ),
              ),
              child: Row(
                children: [
                  _MiniFramePreview(preset: preset, active: isSelected),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preset.ratioLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? AppColors.ink : AppColors.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          preset.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _MiniFramePreview extends StatelessWidget {
  const _MiniFramePreview({required this.preset, required this.active});

  final AspectRatioPreset preset;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final stroke = active ? AppColors.accent : AppColors.inkMuted;
    final fill = active ? AppColors.accent.withValues(alpha: 0.25) : Colors.transparent;

    double w;
    double h;
    switch (preset) {
      case AspectRatioPreset.verticalBlur:
      case AspectRatioPreset.verticalCrop:
        w = 20;
        h = 34;
      case AspectRatioPreset.original:
        w = 34;
        h = 20;
      case AspectRatioPreset.square:
        w = 26;
        h = 26;
    }

    return SizedBox(
      width: 34,
      height: 34,
      child: Center(
        child: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: stroke, width: 1.6),
          ),
          child: preset == AspectRatioPreset.verticalBlur
              ? Center(
                  child: Container(
                    width: w - 4,
                    height: 10,
                    decoration: BoxDecoration(
                      color: stroke,
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
