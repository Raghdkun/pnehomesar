import 'dart:io';

/// What a transfer is doing right now.
enum TransferStatus { queued, running, paused, complete, failed, cancelled }

class TransferEvent {
  const TransferEvent({
    required this.modelId,
    required this.status,
    this.progress,
    this.bytesPerSecond,
    this.timeRemaining,
    this.httpStatus,
    this.checksumSha256,
  });

  final int modelId;
  final TransferStatus status;

  /// 0.0 to 1.0 when known.
  final double? progress;
  final double? bytesPerSecond;
  final Duration? timeRemaining;

  /// The server's answer when a transfer failed with one (403 = link expired).
  final int? httpStatus;

  /// The checksum the file is expected to have, remembered across restarts.
  final String? checksumSha256;
}

/// Moves the bytes. Kept behind an interface so the download logic can be
/// tested without a platform, and the plugin replaced without touching it.
///
/// Implementations must: resume with HTTP Range after a pause or a dropped
/// connection, keep going while the app is in the background where the
/// platform allows it, and report progress.
abstract interface class TransferEngine {
  Stream<TransferEvent> get events;

  /// Call once at app start: reconnects to transfers that kept running, or
  /// finished, while the app was closed.
  Future<void> initialize();

  Future<void> start({
    required int modelId,
    required String url,
    required String checksumSha256,
    required String displayName,
  });

  Future<bool> pause(int modelId);

  Future<bool> resume(int modelId);

  Future<void> cancel(int modelId);

  Future<void> cancelAll();

  /// The latest known state of a model's transfer, if one exists.
  Future<TransferEvent?> current(int modelId);

  /// The partial or completed temporary file for a model.
  Future<File> temporaryFile(int modelId);
}
