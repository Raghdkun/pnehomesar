/// How heavy a model may be before the app warns, or refuses, to open it.
///
/// Both renderers read the whole GLB into memory and then decode every mesh
/// and texture on top of that. Past a certain size the operating system
/// kills the app, or the engine aborts, and neither can be caught. Refusing
/// with an explanation is the only way not to crash.
///
/// These numbers are deliberately conservative starting points. Tune them
/// after testing your own models on your target phones.
abstract final class ModelLimits {
  static const int _mb = 1024 * 1024;

  /// 3D view: ask before opening.
  static const int viewerWarnBytes = 300 * _mb;

  /// 3D view: refuse. A 1.08 GB Unreal export aborted the engine in testing.
  static const int viewerMaxBytes = 600 * _mb;

  /// AR: refuse. AR also needs memory for the camera and tracking.
  static const int arMaxBytes = 200 * _mb;

  /// AR: refuse above this many triangles, whatever the file size.
  static const int arMaxTriangles = 2000000;

  static bool blocksViewer(int? fileSize) => (fileSize ?? 0) > viewerMaxBytes;

  static bool warnsViewer(int? fileSize) => (fileSize ?? 0) > viewerWarnBytes;

  static bool blocksAr({required int? fileSize, int? triangles}) =>
      (fileSize ?? 0) > arMaxBytes || (triangles ?? 0) > arMaxTriangles;
}
