import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';

abstract interface class ModelsRepository {
  /// Models assigned to the signed-in user. Throws an AppFailure.
  Future<ModelsPage> fetchPage(int page);

  /// Throws NotFoundFailure when the model is no longer available.
  Future<HomeModel> fetchOne(int id);

  /// Where to download the GLB from. The link expires; ask again rather
  /// than keeping it.
  ///
  /// With [hd], the link is for the sharper copy for the 3D view.
  Future<DownloadLink> downloadLink(int id, {bool hd = false});

  /// The list as it was last seen online, for showing while offline.
  Future<List<HomeModel>> cached();

  /// Forget the offline copy (on sign-out).
  Future<void> clearCache();
}
