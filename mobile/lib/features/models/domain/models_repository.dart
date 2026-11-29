import 'package:pnehomesar/features/models/domain/home_model.dart';

abstract interface class ModelsRepository {
  /// Models assigned to the signed-in user. Throws an AppFailure.
  Future<ModelsPage> fetchPage(int page);

  /// Throws NotFoundFailure when the model is no longer available.
  Future<HomeModel> fetchOne(int id);

  /// The list as it was last seen online, for showing while offline.
  Future<List<HomeModel>> cached();

  /// Forget the offline copy (on sign-out).
  Future<void> clearCache();
}
