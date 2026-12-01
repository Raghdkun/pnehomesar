import 'package:freezed_annotation/freezed_annotation.dart';

part 'home_model.freezed.dart';
part 'home_model.g.dart';

/// A 3D home as the API describes it (docs/API.md, GET /models).
@freezed
abstract class HomeModel with _$HomeModel {
  const factory HomeModel({
    required int id,
    required String name,
    String? description,
    int? bedrooms,
    double? areaSqm,
    String? scaleNote,

    /// Size of the GLB in bytes.
    int? fileSize,

    /// SHA-256 of the GLB. A cached copy is stale when this differs.
    String? checksumSha256,

    /// The server thinks phones may struggle to show this in AR.
    @Default(false) bool isLargeForAr,

    /// Needs the bearer token.
    String? thumbnailUrl,

    /// Walls and floors for the walk-through, when the server has made
    /// them for this version of the file.
    WalkMapInfo? walkMap,

    /// A sharper copy for the 3D view, when the server has made one. AR
    /// cannot read it and always uses the standard file.
    HdInfo? hd,
    DateTime? publishedAt,
    DateTime? updatedAt,
  }) = _HomeModel;

  factory HomeModel.fromJson(Map<String, dynamic> json) =>
      _$HomeModelFromJson(json);
}

/// The sharper "HD" copy of a model (docs/API.md).
@freezed
abstract class HdInfo with _$HdInfo {
  const factory HdInfo({required int size, required String checksumSha256}) =
      _HdInfo;

  factory HdInfo.fromJson(Map<String, dynamic> json) => _$HdInfoFromJson(json);
}

/// Where to fetch a model's walk map (docs/API.md).
@freezed
abstract class WalkMapInfo with _$WalkMapInfo {
  const factory WalkMapInfo({required String url, @Default(0) int size}) =
      _WalkMapInfo;

  factory WalkMapInfo.fromJson(Map<String, dynamic> json) =>
      _$WalkMapInfoFromJson(json);
}

/// One page of the model list.
@freezed
abstract class ModelsPage with _$ModelsPage {
  const factory ModelsPage({
    required List<HomeModel> items,
    required int currentPage,
    required int lastPage,
    required int total,
  }) = _ModelsPage;

  const ModelsPage._();

  bool get hasMore => currentPage < lastPage;
}
