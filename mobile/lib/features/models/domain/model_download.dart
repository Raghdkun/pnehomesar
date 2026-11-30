import 'package:freezed_annotation/freezed_annotation.dart';

part 'model_download.freezed.dart';
part 'model_download.g.dart';

/// Where to fetch a GLB from (docs/API.md, GET /models/{id}/download).
@freezed
abstract class DownloadLink with _$DownloadLink {
  const factory DownloadLink({
    required String url,
    required int size,
    required String checksumSha256,
    @Default('model.glb') String filename,
    DateTime? expiresAt,
  }) = _DownloadLink;

  factory DownloadLink.fromJson(Map<String, dynamic> json) =>
      _$DownloadLinkFromJson(json);
}

/// A GLB stored on this device.
@freezed
abstract class DownloadedModel with _$DownloadedModel {
  const factory DownloadedModel({
    required int modelId,

    /// File name inside the library directory. Never an absolute path:
    /// iOS changes the app container path between launches.
    required String fileName,
    required String checksumSha256,
    required int size,
    required DateTime downloadedAt,
  }) = _DownloadedModel;

  factory DownloadedModel.fromJson(Map<String, dynamic> json) =>
      _$DownloadedModelFromJson(json);
}

/// What the UI shows for one model's download.
@freezed
sealed class DownloadState with _$DownloadState {
  const factory DownloadState.notDownloaded() = NotDownloaded;

  /// Checking storage and asking the server for a link.
  const factory DownloadState.preparing() = PreparingDownload;

  const factory DownloadState.downloading({
    /// 0.0 to 1.0.
    required double progress,
    double? bytesPerSecond,
    Duration? timeRemaining,
  }) = Downloading;

  const factory DownloadState.paused({required double progress}) =
      DownloadPaused;

  /// Bytes are all here; computing the checksum.
  const factory DownloadState.verifying() = VerifyingDownload;

  const factory DownloadState.downloaded({
    required String path,
    required int size,

    /// Checksum of the stored file. When the server's differs, the model
    /// was replaced and an update is available.
    required String checksumSha256,

    /// Set when an update was tried and failed: the stored copy is still
    /// here and usable, and this says what went wrong.
    String? notice,
  }) = Downloaded;

  const factory DownloadState.failed({required String message}) =
      DownloadFailed;
}
