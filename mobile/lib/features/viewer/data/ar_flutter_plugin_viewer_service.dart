import 'dart:async';
import 'dart:io';

import 'package:ar_flutter_plugin_plus/ar_flutter_plugin_plus.dart';
import 'package:ar_flutter_plugin_plus/datatypes/config_planedetection.dart';
import 'package:ar_flutter_plugin_plus/datatypes/hittest_result_types.dart';
import 'package:ar_flutter_plugin_plus/datatypes/node_types.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin_plus/models/ar_anchor.dart';
import 'package:ar_flutter_plugin_plus/models/ar_node.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';

/// [ArViewerService] on `ar_flutter_plugin_plus`: ARKit + SceneKit on iOS,
/// ARCore + Filament on Android. This is the only file that imports the
/// plugin.
class ArFlutterPluginViewerService implements ArViewerService {
  const ArFlutterPluginViewerService();

  /// Answered by MainActivity.kt and AppDelegate.swift.
  static const _channel = MethodChannel('pnehomesar/ar');

  @override
  Future<ArAvailability> availability() async {
    try {
      // Android answers null while ARCore is still asking Google Play
      // about this device (first launch, slow network). The answer is kept
      // for the whole app run, so "not yet known" must not become "no".
      for (var attempt = 0; attempt < 4; attempt++) {
        final supported = await _channel.invokeMethod<bool>('isSupported');

        if (supported != null) {
          return supported
              ? ArAvailability.supported
              : ArAvailability.unsupported;
        }

        await Future<void>.delayed(const Duration(seconds: 1));
      }

      return ArAvailability.unsupported;
    } on Object {
      // No answer means no AR: the 3D view still works.
      return ArAvailability.unsupported;
    }
  }

  /// On Android the plugin holds the file in the Java heap twice while it
  /// loads: once as it is read, once as the buffer handed to the renderer.
  /// Running out there is fatal and cannot be caught, so a model must fit
  /// twice with room left for the rest of the app.
  @override
  Future<int?> maxModelBytes() async {
    if (!Platform.isAndroid) return null;

    try {
      final heap = await _channel.invokeMethod<int>('heapLimitBytes');

      return heap == null ? null : arModelBytesForHeap(heap);
    } on Object {
      return null;
    }
  }

  @override
  Widget buildView({required ValueChanged<ArSession> onSessionCreated}) =>
      _PluginArView(onSessionCreated: onSessionCreated);
}

/// Heap kept free for everything else in the app while a model loads.
const int kArHeapReserveBytes = 96 * 1024 * 1024;

/// See [ArFlutterPluginViewerService.maxModelBytes].
@visibleForTesting
int arModelBytesForHeap(int heapBytes) {
  final usable = heapBytes - kArHeapReserveBytes;

  return usable <= 0 ? 0 : usable ~/ 2;
}

class _PluginArView extends StatefulWidget {
  const _PluginArView({required this.onSessionCreated});

  final ValueChanged<ArSession> onSessionCreated;

  @override
  State<_PluginArView> createState() => _PluginArViewState();
}

class _PluginArViewState extends State<_PluginArView> {
  _PluginArSession? _session;

  @override
  Widget build(BuildContext context) => PluginErrorTrap(
    onError: (message) => _session?.reportError(message),
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: ARView(
        planeDetectionConfig: PlaneDetectionConfig.horizontal,
        onARViewCreated: (session, objects, anchors, _) {
          final created = _PluginArSession(session, objects, anchors)..start();

          _session = created;
          widget.onSessionCreated(created);
        },
      ),
    ),
  );
}

/// The plugin reports native errors (a model that would not load, a session
/// that would not start) only by showing its own snackbar with the raw
/// message. This sits where the plugin looks for a place to show it, hands
/// the message to the app instead, and shows nothing itself.
@visibleForTesting
class PluginErrorTrap extends ScaffoldMessenger {
  const PluginErrorTrap({
    required this.onError,
    required super.child,
    super.key,
  });

  final ValueChanged<String> onError;

  @override
  ScaffoldMessengerState createState() => _PluginErrorTrapState();
}

class _PluginErrorTrapState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final content = snackBar.content;

    (widget as PluginErrorTrap).onError(
      content is Text ? content.data ?? '' : '',
    );

    final controller = super.showSnackBar(
      snackBar,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
    removeCurrentSnackBar();

    return controller;
  }
}

class _PluginArSession implements ArSession {
  _PluginArSession(this._session, this._objects, this._anchors);

  final ARSessionManager _session;
  final ARObjectManager _objects;
  final ARAnchorManager _anchors;
  final _events = StreamController<ArEvent>.broadcast();

  ARPlaneAnchor? _anchor;
  ARNode? _node;
  bool _disposed = false;

  @override
  Stream<ArEvent> get events => _events.stream;

  /// The plugin's iOS side never sends tracking updates.
  @override
  bool get reportsTracking => !Platform.isIOS;

  /// A native error the plugin tried to show as a snackbar.
  void reportError(String message) {
    if (_disposed) return;

    debugPrint('AR plugin error: $message');

    final lower = message.toLowerCase();

    _events.add(
      lower.contains('load') || lower.contains('renderable')
          ? const ArModelLoadFailed()
          : const ArSessionFailed(
              'AR could not start on this device. Close other apps that '
              'use the camera and try again.',
            ),
    );
  }

  void start() {
    unawaited(_session.onInitialize());

    // The plugin shrinks models by default (0.4 on iOS, 0.33 on Android).
    // Life size needs exactly 1: one glTF unit is one metre.
    _objects.onInitialize(iosScaleFactor: 1, androidScaleFactor: 1);

    _session
      ..onPlaneOrPointTap = (hits) {
        if (_disposed || hits.isEmpty) return;

        // Prefer a detected plane over a loose feature point.
        final hit = hits.firstWhere(
          (hit) => hit.type == ARHitTestResultType.plane,
          orElse: () => hits.first,
        );

        _events.add(ArSurfaceTapped(ArSurfacePoint(hit.worldTransform)));
      }
      ..onTrackingStateChanged = (state, _) {
        if (_disposed) return;

        _events.add(
          ArTrackingChanged(
            state.toUpperCase().contains('NORMAL') ||
                    state.toUpperCase() == 'TRACKING'
                ? ArTracking.normal
                : ArTracking.limited,
          ),
        );
      };
  }

  /// Android takes an absolute path. iOS resolves the name against the
  /// app's Documents folder, so the library's location is expressed
  /// relative to it.
  Future<String> _uriFor(String filePath) async {
    if (!Platform.isIOS) return filePath;

    final documents = (await getApplicationDocumentsDirectory()).path;
    final container = File(documents).parent.path;

    return filePath.startsWith('$container/')
        ? '../${filePath.substring(container.length + 1)}'
        : filePath;
  }

  @override
  Future<bool> placeModel({
    required String filePath,
    required ArSurfacePoint surface,
    required ArPlacement placement,
  }) async {
    if (_disposed) return false;

    await removeModel();

    try {
      final anchor = ARPlaneAnchor(transformation: surface.worldTransform);

      if (!((await _anchors.addAnchor(anchor)) ?? false)) return false;

      final node = ARNode(
        type: NodeType.fileSystemAppFolderGLB,
        uri: await _uriFor(filePath),
        transformation: placement.toMatrix(),
      );

      if (!((await _objects.addNode(node, planeAnchor: anchor)) ?? false)) {
        _anchors.removeAnchor(anchor);
        return false;
      }

      _anchor = anchor;
      _node = node;

      return true;
    } on Object catch (error) {
      debugPrint('AR model placement failed: $error');
      return false;
    }
  }

  @override
  Future<void> updatePlacement(ArPlacement placement) async {
    // Setting the transform notifies the native side.
    _node?.transform = placement.toMatrix();
  }

  @override
  Future<void> removeModel() async {
    final node = _node;
    final anchor = _anchor;

    _node = null;
    _anchor = null;

    if (node != null) _objects.removeNode(node);
    if (anchor != null) _anchors.removeAnchor(anchor);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    await removeModel();
    await _session.dispose();
    await _events.close();
  }
}

final arViewerServiceProvider = Provider<ArViewerService>(
  (ref) => const ArFlutterPluginViewerService(),
);

/// Device-specific size limit for AR, asked once per app run.
final arMaxModelBytesProvider = FutureProvider<int?>(
  (ref) => ref.watch(arViewerServiceProvider).maxModelBytes(),
);

/// Asked once per app run; the answer cannot change while the app is open.
final arAvailabilityProvider = FutureProvider<ArAvailability>(
  (ref) => ref.watch(arViewerServiceProvider).availability(),
);
