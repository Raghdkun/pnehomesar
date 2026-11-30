import 'dart:async';
import 'dart:io';

import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/transfer_engine.dart';

/// A transfer engine the test drives by hand: nothing moves until the test
/// says so.
class FakeTransferEngine implements TransferEngine {
  FakeTransferEngine(this.directory);

  final Directory directory;
  final _events = StreamController<TransferEvent>.broadcast(sync: true);

  final List<({int modelId, String url, String checksum})> started = [];
  final Map<int, TransferEvent> _current = {};

  bool pauseSucceeds = true;
  bool resumeSucceeds = true;
  bool initialized = false;
  int cancelAllCalls = 0;

  /// Thrown by [start] and [cancelAll] when set: the platform plugin failing.
  Error? startError;
  Error? cancelAllError;

  @override
  Stream<TransferEvent> get events => _events.stream;

  @override
  Future<void> initialize() async => initialized = true;

  @override
  Future<void> start({
    required int modelId,
    required String url,
    required String checksumSha256,
    required String displayName,
  }) async {
    if (startError case final Error error) throw error;

    await cancel(modelId);
    started.add((modelId: modelId, url: url, checksum: checksumSha256));
    _current[modelId] = TransferEvent(
      modelId: modelId,
      status: TransferStatus.queued,
      checksumSha256: checksumSha256,
    );
  }

  @override
  Future<bool> pause(int modelId) async => pauseSucceeds;

  @override
  Future<bool> resume(int modelId) async => resumeSucceeds;

  @override
  Future<void> cancel(int modelId) async {
    _current.remove(modelId);

    final file = await temporaryFile(modelId);
    if (file.existsSync()) file.deleteSync();
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    if (cancelAllError case final Error error) throw error;

    _current.clear();
  }

  @override
  Future<TransferEvent?> current(int modelId) async => _current[modelId];

  @override
  Future<File> temporaryFile(int modelId) async =>
      File('${directory.path}/transfer_$modelId.part');

  /// Pretend a transfer exists from before the app was restarted.
  void seed(TransferEvent event) => _current[event.modelId] = event;

  void emit(TransferEvent event) {
    _current[event.modelId] = event;
    _events.add(event);
  }

  void progress(int modelId, double value) => emit(
    TransferEvent(
      modelId: modelId,
      status: TransferStatus.running,
      progress: value,
      bytesPerSecond: 2 * 1024 * 1024,
      timeRemaining: const Duration(seconds: 90),
      checksumSha256: _current[modelId]?.checksumSha256,
    ),
  );

  /// The bytes arrive and the transfer finishes.
  Future<void> complete(int modelId, List<int> bytes) async {
    (await temporaryFile(modelId)).writeAsBytesSync(bytes);
    emit(
      TransferEvent(
        modelId: modelId,
        status: TransferStatus.complete,
        checksumSha256: _current[modelId]?.checksumSha256,
      ),
    );
  }

  void fail(int modelId, {int? httpStatus}) => emit(
    TransferEvent(
      modelId: modelId,
      status: TransferStatus.failed,
      httpStatus: httpStatus,
    ),
  );
}

class FakeDeviceConditions implements DeviceConditions {
  FakeDeviceConditions({
    this.free = 64 * 1024 * 1024 * 1024,
    this.mobile = false,
  });

  int? free;
  bool mobile;

  @override
  Future<int?> freeBytes() async => free;

  @override
  Future<bool> onMobileData() async => mobile;
}
