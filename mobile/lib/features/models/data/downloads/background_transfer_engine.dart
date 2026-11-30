import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pnehomesar/features/models/data/downloads/transfer_engine.dart';

/// [TransferEngine] on the `background_downloader` plugin: a background
/// URLSession on iOS, WorkManager on Android. Both resume with Range.
class BackgroundTransferEngine implements TransferEngine {
  BackgroundTransferEngine({FileDownloader? downloader})
    : _downloader = downloader ?? FileDownloader();

  final FileDownloader _downloader;
  final _events = StreamController<TransferEvent>.broadcast();
  StreamSubscription<TaskUpdate>? _subscription;

  static const _group = 'models';
  static const _directory = 'model_downloads';

  static String _taskId(int modelId) => 'model-$modelId';

  static int? _modelId(Task task) =>
      int.tryParse(task.taskId.replaceFirst('model-', ''));

  static String? _checksum(Task task) {
    try {
      final meta = jsonDecode(task.metaData) as Map<String, dynamic>;

      return meta['checksum'] as String?;
    } on Object {
      return null;
    }
  }

  @override
  Stream<TransferEvent> get events => _events.stream;

  @override
  Future<void> initialize() async {
    _subscription ??= _downloader.updates.listen(_onUpdate);

    _downloader.configureNotification(
      running: const TaskNotification('Downloading model', '{displayName}'),
      complete: const TaskNotification('Model downloaded', '{displayName}'),
      error: const TaskNotification('Download failed', '{displayName}'),
      paused: const TaskNotification('Download paused', '{displayName}'),
      progressBar: true,
    );

    // Tracks tasks in a database and delivers updates that happened while
    // the app was not running.
    await _downloader.start();
  }

  void _onUpdate(TaskUpdate update) {
    final modelId = _modelId(update.task);

    if (modelId == null || update.task.group != _group) return;

    switch (update) {
      case TaskStatusUpdate():
        final status = _map(update.status);

        if (status != null) {
          _events.add(
            TransferEvent(
              modelId: modelId,
              status: status,
              // A refused request is reported as an exception; the plain
              // status code field is only filled in for successful ones.
              httpStatus: switch (update.exception) {
                TaskHttpException(:final httpResponseCode) => httpResponseCode,
                _ => update.responseStatusCode,
              },
              checksumSha256: _checksum(update.task),
            ),
          );
        }
      case TaskProgressUpdate():
        // Negative values are status codes, not progress.
        if (update.progress >= 0) {
          _events.add(
            TransferEvent(
              modelId: modelId,
              status: TransferStatus.running,
              progress: update.progress.clamp(0, 1).toDouble(),
              bytesPerSecond: update.hasNetworkSpeed
                  ? update.networkSpeed * 1024 * 1024
                  : null,
              timeRemaining: update.hasTimeRemaining
                  ? update.timeRemaining
                  : null,
              checksumSha256: _checksum(update.task),
            ),
          );
        }
    }
  }

  static TransferStatus? _map(TaskStatus status) => switch (status) {
    TaskStatus.enqueued || TaskStatus.waitingToRetry => TransferStatus.queued,
    TaskStatus.running => TransferStatus.running,
    TaskStatus.paused => TransferStatus.paused,
    TaskStatus.complete => TransferStatus.complete,
    TaskStatus.canceled => TransferStatus.cancelled,
    TaskStatus.failed || TaskStatus.notFound => TransferStatus.failed,
  };

  @override
  Future<void> start({
    required int modelId,
    required String url,
    required String checksumSha256,
    required String displayName,
  }) async {
    // A leftover task or partial file for this model belongs to an older
    // link or an older version of the file: start clean.
    await cancel(modelId);
    await _askForNotifications();

    final task = DownloadTask(
      taskId: _taskId(modelId),
      url: url,
      filename: '$modelId.part',
      directory: _directory,
      baseDirectory: BaseDirectory.applicationSupport,
      group: _group,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 3,
      displayName: displayName,
      metaData: jsonEncode({'checksum': checksumSha256}),
    );

    if (!await _downloader.enqueue(task)) {
      _events.add(
        TransferEvent(modelId: modelId, status: TransferStatus.failed),
      );
    }
  }

  bool _askedForNotifications = false;

  /// Android 13 and later show the download-progress notification only
  /// with permission. Asked once, when the first download starts, so the
  /// reason is obvious. A refusal changes nothing else: the download runs.
  Future<void> _askForNotifications() async {
    if (_askedForNotifications || !Platform.isAndroid) return;
    _askedForNotifications = true;

    try {
      final permissions = _downloader.permissions;
      final status = await permissions.status(PermissionType.notifications);

      if (status == PermissionStatus.undetermined ||
          status == PermissionStatus.denied) {
        await permissions.request(PermissionType.notifications);
      }
    } on Object {
      // Notifications are a convenience, never a reason to fail a download.
    }
  }

  @override
  Future<bool> pause(int modelId) async {
    final task = await _downloader.taskForId(_taskId(modelId));

    return task is DownloadTask && await _downloader.pause(task);
  }

  @override
  Future<bool> resume(int modelId) async {
    final task = await _downloader.taskForId(_taskId(modelId));

    return task is DownloadTask && await _downloader.resume(task);
  }

  @override
  Future<void> cancel(int modelId) async {
    await _downloader.cancelTaskWithId(_taskId(modelId));
    await _downloader.database.deleteRecordWithId(_taskId(modelId));

    final file = await temporaryFile(modelId);
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<void> cancelAll() async {
    await _downloader.reset(group: _group);
    await _downloader.database.deleteAllRecords(group: _group);

    final directory = Directory(
      '${(await getApplicationSupportDirectory()).path}/$_directory',
    );
    if (directory.existsSync()) await directory.delete(recursive: true);
  }

  @override
  Future<TransferEvent?> current(int modelId) async {
    final record = await _downloader.database.recordForId(_taskId(modelId));

    if (record == null) return null;

    final status = _map(record.status);

    return status == null
        ? null
        : TransferEvent(
            modelId: modelId,
            status: status,
            progress: record.progress >= 0 ? record.progress : null,
            checksumSha256: _checksum(record.task),
          );
  }

  @override
  Future<File> temporaryFile(int modelId) async => File(
    '${(await getApplicationSupportDirectory()).path}/$_directory/$modelId.part',
  );

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _events.close();
  }
}

final transferEngineProvider = Provider<TransferEngine>((ref) {
  final engine = BackgroundTransferEngine();
  ref.onDispose(engine.dispose);

  return engine;
});
