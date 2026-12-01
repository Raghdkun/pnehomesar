import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:pnehomesar/features/viewer/data/camera_permission.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';

class FakeArSession implements ArSession {
  final _events = StreamController<ArEvent>.broadcast(sync: true);

  bool placeSucceeds = true;
  bool disposed = false;
  int removals = 0;
  String? placedFile;
  ArPlacement? placement;
  final List<ArPlacement> updates = [];

  @override
  Stream<ArEvent> get events => _events.stream;

  @override
  bool reportsTracking = true;

  void emit(ArEvent event) => _events.add(event);

  /// The user taps a detected surface.
  void tapSurface() =>
      emit(ArSurfaceTapped(ArSurfacePoint(Matrix4.identity())));

  @override
  Future<bool> placeModel({
    required String filePath,
    required ArSurfacePoint surface,
    required ArPlacement placement,
  }) async {
    if (!placeSucceeds) return false;

    placedFile = filePath;
    this.placement = placement;

    return true;
  }

  @override
  Future<void> updatePlacement(ArPlacement placement) async {
    this.placement = placement;
    updates.add(placement);
  }

  @override
  Future<void> removeModel() async {
    removals++;
    placedFile = null;
  }

  @override
  Future<void> dispose() async => disposed = true;
}

class FakeArViewerService implements ArViewerService {
  FakeArViewerService({this.support = ArAvailability.supported});

  ArAvailability support;
  final session = FakeArSession();
  int viewsBuilt = 0;

  @override
  Future<ArAvailability> availability() async => support;

  /// What the device says it can load in AR; null means no device limit.
  int? deviceMaxBytes;

  @override
  Future<int?> maxModelBytes() async => deviceMaxBytes;

  @override
  Widget buildView({required ValueChanged<ArSession> onSessionCreated}) {
    viewsBuilt++;

    return _FakeArView(onReady: () => onSessionCreated(session));
  }
}

class _FakeArView extends StatefulWidget {
  const _FakeArView({required this.onReady});

  final VoidCallback onReady;

  @override
  State<_FakeArView> createState() => _FakeArViewState();
}

class _FakeArViewState extends State<_FakeArView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady());
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(key: Key('fake-ar-view'));
}

class FakeCameraPermission implements CameraPermission {
  FakeCameraPermission({
    this.current = CameraAccess.granted,
    CameraAccess? afterRequest,
  }) : afterRequest = afterRequest ?? current;

  CameraAccess current;

  /// What the system prompt results in.
  CameraAccess afterRequest;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<CameraAccess> status() async => current;

  @override
  Future<CameraAccess> request() async {
    requests++;

    return current = afterRequest;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}
