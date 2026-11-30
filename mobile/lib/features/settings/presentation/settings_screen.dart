import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pnehomesar/core/config/env.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/formatters.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/models/data/downloads/local_data_cleaner.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';

final packageInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('Sign out?'),
        content: const Text(
          'You will need your email and password to sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // Telling the server can take a few seconds on a poor connection.
    // Show that something is happening and stop a second tap.
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(
            child: CircularProgressIndicator.adaptive(
              key: Key('settings-signing-out'),
              semanticsLabel: 'Signing out',
            ),
          ),
        ),
      ),
    );

    // Local data is cleared by the app when the session ends. The router
    // leaves this screen, and the progress dialog with it.
    final navigator = Navigator.of(context, rootNavigator: true);

    try {
      await ref.read(authControllerProvider.notifier).signOut();
    } finally {
      if (navigator.mounted && navigator.canPop()) navigator.pop();
    }
  }

  Future<void> _clearDownloads(
    BuildContext context,
    WidgetRef ref,
    int bytes,
  ) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('Clear downloaded models?'),
        content: Text(
          'This frees ${formatBytes(bytes)}. Your models stay assigned to '
          'you and can be downloaded again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref.read(localDataCleanerProvider).clearDownloads();
    ref
      ..invalidate(downloadControllerProvider)
      ..invalidate(downloadedBytesProvider);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Downloaded models cleared.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final user = ref.watch(authControllerProvider).value;
    final info = ref.watch(packageInfoProvider).value;
    final downloaded = ref.watch(downloadedBytesProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: ListView(
          children: [
            const _SectionLabel('Account'),
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(user?.name ?? ''),
              subtitle: Text(user?.email ?? ''),
            ),
            ListTile(
              key: const Key('settings-sign-out'),
              leading: Icon(
                Icons.logout_rounded,
                color: theme.colorScheme.error,
              ),
              title: Text(
                'Sign out',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              onTap: () => _signOut(context, ref),
            ),
            const Divider(),
            const _SectionLabel('Storage'),
            ListTile(
              key: const Key('settings-clear-downloads'),
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear downloaded models'),
              subtitle: Text(switch (downloaded) {
                null => 'Calculating',
                0 => 'Nothing downloaded',
                final int bytes => '${formatBytes(bytes)} on this device',
              }),
              enabled: (downloaded ?? 0) > 0,
              onTap: () => _clearDownloads(context, ref, downloaded ?? 0),
            ),
            const Divider(),
            const _SectionLabel('About'),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Version'),
              subtitle: Text(
                info == null
                    ? 'Loading'
                    : '${info.version} (${info.buildNumber})'
                          '${Env.isProduction ? '' : ' · ${Env.name}'}',
              ),
            ),
          ],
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
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md, Gaps.xs),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
