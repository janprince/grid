import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/models.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../payments/pay_groups.dart';

/// The fast repeat tasks people open GRID for.
/// TV, airtime, data and fibre use category artwork. Power and water use
/// their billers' marks.
class PayShortcuts extends StatelessWidget {
  const PayShortcuts({super.key});

  static const _markSize = 52.0;
  static const _billers = [
    UtilityType.ecg,
    UtilityType.water,
    UtilityType.dstv,
    UtilityType.airtime,
    UtilityType.dataBundle,
    UtilityType.internet,
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
        itemCount: _billers.length,
        separatorBuilder: (_, _) => Gaps.lg,
        itemBuilder: (context, i) {
          final type = _billers[i];
          final group = PayGroup.of(type);
          final icon = switch (group) {
            PayGroup.tv => 'tv',
            PayGroup.airtime => 'airtime',
            PayGroup.data => 'data',
            PayGroup.internet => 'fibre',
            _ => null,
          };
          return _Shortcut(
            label: group == PayGroup.internet ? 'Fibre' : type.shortLabel,
            onTap: () =>
                context.push(group?.route ?? Routes.payFlow(type.name)),
            child: icon == null
                ? BillerMark(type, size: _markSize)
                : Container(
                    width: _markSize,
                    height: _markSize,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.navy,
                      borderRadius: Corners.smRadius,
                    ),
                    child: Image.asset(
                      'assets/images/pay_shortcuts/$icon.webp',
                      width: 38,
                      height: 38,
                      excludeFromSemantics: true,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
          );
        },
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: Corners.rowRadius,
      child: SizedBox(
        width: 64,
        child: Column(
          children: [
            child,
            Gaps.sm,
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.ink,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
