import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/data/ar_flutter_plugin_viewer_service.dart';

void main() {
  testWidgets('captures what the AR plugin would show as a raw snackbar', (
    tester,
  ) async {
    final messages = <String>[];
    late BuildContext pluginContext;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PluginErrorTrap(
            onError: messages.add,
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  pluginContext = context;

                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );

    // Exactly what ARSessionManager.onError does.
    ScaffoldMessenger.of(pluginContext).showSnackBar(
      SnackBar(
        content: const Text('Error loading model: out of memory'),
        action: SnackBarAction(
          label: 'HIDE',
          onPressed: ScaffoldMessenger.of(pluginContext).hideCurrentSnackBar,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(messages, ['Error loading model: out of memory']);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('HIDE'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
