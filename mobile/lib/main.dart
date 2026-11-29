import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/app.dart';
import 'package:pnehomesar/core/config/env.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Env.validate();

  // Nothing unhandled should ever reach the user as a red screen or a
  // silent crash. Failures the app expects are handled where they happen;
  // these handlers are the last line for the ones it does not.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught error: $error\n$stack');
    return true;
  };

  if (kReleaseMode) {
    ErrorWidget.builder = (_) => const Material(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Something went wrong on this screen. Go back and try again.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  runApp(
    // Failed loads show an error with a Try again button; they are not
    // retried silently in the background.
    ProviderScope(retry: (_, _) => null, child: const PneHomesApp()),
  );
}
