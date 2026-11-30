import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';

/// What the person picked: one of GRID's areas, or a name they typed for a
/// place GRID doesn't serve yet (fine for paying bills).
class AreaChoice {
  const AreaChoice(this.name, [this.area]);

  final String name;
  final ServiceArea? area;
}

/// The areas GRID serves, searchable, grouped by region with Greater Accra
/// first. Typing a place that isn't listed offers to use it as written.
Future<AreaChoice?> showAreaPicker(BuildContext context, {String? current}) =>
    showModalBottomSheet<AreaChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AreaPicker(current: current),
    );

class _AreaPicker extends ConsumerStatefulWidget {
  const _AreaPicker({this.current});

  final String? current;

  @override
  ConsumerState<_AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends ConsumerState<_AreaPicker> {
  final _search = TextEditingController();
  String _query = '';

  static const _regionOrder = [
    'Greater Accra',
    'Ashanti',
    'Central',
    'Eastern',
    'Western',
    'Northern',
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final areas = ref.watch(serviceAreasProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.xl,
              Insets.lg,
              Insets.xl,
              Insets.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Choose your area', style: AppText.title),
                Gaps.md,
                TextField(
                  controller: _search,
                  autofocus: false,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    hintText: 'Search, e.g. Kwabenya',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (areas) {
              AsyncData(:final value) => _list(value, scroll),
              AsyncError() => _unavailable(scroll),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }

  Widget _list(List<ServiceArea> all, ScrollController scroll) {
    final q = _query.toLowerCase();
    final matches = all
        .where((a) => q.isEmpty || a.name.toLowerCase().contains(q))
        .toList();
    int rank(String region) {
      final i = _regionOrder.indexOf(region);
      return i < 0 ? _regionOrder.length : i;
    }

    matches.sort((a, b) {
      final byRegion = rank(a.region).compareTo(rank(b.region));
      return byRegion != 0 ? byRegion : a.name.compareTo(b.name);
    });
    final exact = matches.any((a) => a.name.toLowerCase() == q);

    final rows = <Widget>[];
    String? region;
    for (final area in matches) {
      if (area.region != region) {
        region = area.region;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(Insets.xl, 18, Insets.xl, 6),
            child: Text(region.toUpperCase(), style: AppText.overline),
          ),
        );
      }
      final selected =
          area.name.toLowerCase() == widget.current?.trim().toLowerCase();
      rows.add(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: Insets.xl),
          title: Text(area.name, style: AppText.body),
          trailing: selected
              ? const Icon(Icons.check_rounded, color: AppColors.navy)
              : null,
          onTap: () => Navigator.pop(context, AreaChoice(area.name, area)),
        ),
      );
    }
    if (q.isNotEmpty && !exact) {
      rows.add(_typedRow(_query));
    }
    if (rows.isEmpty) {
      rows.add(
        const Padding(
          padding: EdgeInsets.all(Insets.xl),
          child: Text('Type your area to search.', style: AppText.bodyMuted),
        ),
      );
    }
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 24),
      children: rows,
    );
  }

  /// When the list can't load, the area can still be typed.
  Widget _unavailable(ScrollController scroll) => ListView(
    controller: scroll,
    padding: const EdgeInsets.all(Insets.xl),
    children: [
      const Text(
        'Couldn’t load GRID’s areas. Type your area above, or try again.',
        style: AppText.bodyMuted,
      ),
      Gaps.md,
      OutlinedButton(
        onPressed: () => ref.invalidate(serviceAreasProvider),
        child: const Text('Try again'),
      ),
      if (_query.isNotEmpty) _typedRow(_query),
    ],
  );

  Widget _typedRow(String name) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: Insets.xl),
    leading: const Icon(Icons.edit_location_alt_outlined),
    title: Text('Use “$name”', style: AppText.body),
    subtitle: const Text(
      'GRID doesn’t book services here yet. You can still pay bills for '
      'this home.',
      style: AppText.caption,
    ),
    onTap: () => Navigator.pop(context, AreaChoice(name)),
  );
}
