import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';

class NozzleControlCard extends StatelessWidget {
  const NozzleControlCard({
    super.key,
    required this.enabled,
    required this.angleDegrees,
    required this.onChanged,
    required this.onChangeEnd,
    this.compact = false,
  });

  final bool enabled;
  final int angleDegrees;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;
  final bool compact;

  // Exact angles used by Arduino RoverKit `look(20)` (Right), `90` (Center), `look(160)` (Left)
  static const List<(int, String)> _presets = [
    (20, '20° Phải'),
    (90, '90° Giữa'),
    (160, '160° Trái'),
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.45,
      child: IgnorePointer(
        ignoring: !enabled,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showInlinePresets = constraints.maxWidth >= 380;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.rotate_90_degrees_cw,
                        size: 17,
                        color: AppColors.waterBlue,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Góc vòi phun',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$angleDegrees°',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.waterBlue,
                        ),
                      ),
                      if (showInlinePresets) ...[
                        const SizedBox(width: 8),
                        for (var i = 0; i < _presets.length; i++) ...[
                          _PresetChip(
                            label: _presets[i].$2,
                            selected: angleDegrees == _presets[i].$1,
                            accentColor: AppColors.waterBlue,
                            onTap: () => onChangeEnd(_presets[i].$1),
                          ),
                          if (i < _presets.length - 1) const SizedBox(width: 4),
                        ],
                      ],
                    ],
                  ),
                  SizedBox(
                    height: compact ? 28 : 32,
                    child: Slider(
                      value: angleDegrees.clamp(0, 180).toDouble(),
                      min: 0,
                      max: 180,
                      divisions: 36,
                      onChanged: (val) => onChanged(val.round()),
                      onChangeEnd: (val) => onChangeEnd(val.round()),
                    ),
                  ),
                  if (!showInlinePresets)
                    Row(
                      children: [
                        for (final preset in _presets)
                          Expanded(
                            child: Center(
                              child: _PresetChip(
                                label: preset.$2,
                                selected: angleDegrees == preset.$1,
                                accentColor: AppColors.waterBlue,
                                onTap: () => onChangeEnd(preset.$1),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.22)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? accentColor : AppColors.border,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: selected ? accentColor : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
