import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/routing/app_router.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/local_data_cleaner.dart';

class PneHomesApp extends ConsumerStatefulWidget {
  const PneHomesApp({super.key});

  @override
  ConsumerState<PneHomesApp> createState() => _PneHomesAppState();
}

class _PneHomesAppState extends ConsumerState<PneHomesApp> {
  @override
  void initState() {
    super.initState();
    // Reconnect to downloads that kept running while the app was closed.
    unawaited(ref.read(transferEngineProvider).initialize());
  }

  @override
  Widget build(BuildContext context) {
    // However a session ends (sign-out, revoked token, deactivated account),
    // nothing that user downloaded stays on the device for the next one.
    // That includes a session that ended while the app was closed: when the
    // app starts and finds nobody signed in (loading, then no user),
    // anything left behind is removed too.
    ref.listen(authControllerProvider, (previous, next) {
      final signedOut = next.hasValue && next.value == null;
      final wasSignedOut =
          previous != null && previous.hasValue && previous.value == null;

      if (signedOut && !wasSignedOut) {
        unawaited(ref.read(localDataCleanerProvider).clearEverything());

        // Thumbnails held in memory belong to the previous user as well.
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
      }
    });

    return MaterialApp.router(
      title: 'PNEHOMES AR',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
