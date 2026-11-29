import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pnehomesar/app.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/features/models/data/models_cache.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/settings/presentation/settings_screen.dart';

import 'fakes.dart';

/// Overrides that replace everything touching the platform or the network:
/// the HTTP adapter, secure storage, the cache directory and package info.
/// The real client, interceptors, repositories, controllers, router and
/// screens all run.
List<Override> appOverrides({
  required FakeApiAdapter api,
  required InMemorySessionStorage storage,
  required Directory cacheDirectory,
}) => [
  sessionStorageProvider.overrideWithValue(storage),
  dioProvider.overrideWith((ref) {
    final dio = buildDio(
      ref.watch(sessionHolderProvider),
      baseUrl: 'https://api.test/api/v1',
    )..httpClientAdapter = api;
    ref.onDispose(dio.close);
    return dio;
  }),
  modelsCacheProvider.overrideWithValue(
    ModelsCache(directory: () async => cacheDirectory),
  ),
  packageInfoProvider.overrideWith(
    (ref) async => PackageInfo(
      appName: 'PNEHOMES AR',
      packageName: 'com.raghdkun.pnehomesar',
      version: '1.0.0',
      buildNumber: '1',
    ),
  ),
];

extension PumpApp on WidgetTester {
  /// Lets real asynchronous work finish (the cache file, the fake HTTP
  /// adapter) and the UI catch up. Widget tests run on a fake clock, where
  /// real I/O only advances inside runAsync.
  Future<void> settleIo() async {
    for (var round = 0; round < 25; round++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pump(const Duration(milliseconds: 100));

      // A few rounds always: the spinner may not have appeared yet.
      if (round >= 4 &&
          find.bySubtype<ProgressIndicator>().evaluate().isEmpty) {
        break;
      }
    }

    await pumpAndSettle();
  }

  /// The whole app, starting at the router's initial location.
  Future<void> pumpApp(List<Override> overrides) => pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: const PneHomesApp(),
    ),
  );

  /// One screen with the app theme, for focused widget tests.
  Future<void> pumpScreen(
    Widget screen, {
    List<Override> overrides = const [],
  }) => pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ),
  );
}
