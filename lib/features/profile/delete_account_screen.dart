import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/api/api_exception.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/widgets.dart';

/// Deletes the GRID account, which GRID Pro shares, as Google Play and the
/// App Store require. Says plainly what goes and what GRID has to keep, and
/// when something still under way means it has to wait.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  bool _deleting = false;
  List<String> _problems = const [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppHeader(
        title: 'Delete account',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(Insets.xl),
          children: [
            const Text('Delete your GRID account', style: AppText.title),
            Gaps.sm,
            const Text(
              'This deletes your account in GRID and in GRID Pro. It can’t be '
              'undone.',
              style: AppText.bodyMuted,
            ),
            const SizedBox(height: 24),
            const _Section(
              title: 'What’s deleted',
              items: [
                'Your name, email and phone number',
                'Your homes and saved accounts',
                'Addresses on your past bookings',
                'If you work on GRID Pro: your profile, ID photos, portfolio '
                    'and payout details',
              ],
            ),
            const SizedBox(height: 20),
            const _Section(
              title: 'What GRID keeps',
              items: [
                'Receipts for payments and bookings, without your name. GRID '
                    'must keep financial records.',
              ],
            ),
            const SizedBox(height: 24),
            for (final problem in _problems) ...[
              InfoBanner.warning(message: problem),
              Gaps.md,
            ],
            SecondaryButton(
              label: _deleting ? 'Deleting…' : 'Delete my account',
              danger: true,
              onPressed: _deleting ? null : _confirmAndDelete,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAndDelete() async {
    final confirmed = await showConfirmationSheet(
      context,
      title: 'Delete your account?',
      message:
          'Your GRID and GRID Pro account will be deleted for good. You can '
          'sign up again later with the same number.',
      confirmLabel: 'Delete account',
      cancelLabel: 'Keep my account',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _deleting = true;
      _problems = const [];
    });
    try {
      // Signs out on success; the router then shows sign-in.
      await ref.read(sessionProvider.notifier).deleteAccount();
    } on ApiException catch (e) {
      if (!mounted) return;
      final reasons = e.detail['reasons'];
      setState(() {
        _deleting = false;
        _problems = reasons is List && reasons.isNotEmpty
            ? [for (final r in reasons) '$r']
            : [e.message];
      });
    }
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.heading),
        Gaps.sm,
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 8, right: 10),
                  child: CircleAvatar(
                    radius: 2.5,
                    backgroundColor: AppColors.muted,
                  ),
                ),
                Expanded(child: Text(item, style: AppText.body)),
              ],
            ),
          ),
      ],
    );
  }
}
