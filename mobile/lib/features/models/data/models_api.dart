import 'package:dio/dio.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';

class ModelsApi {
  const ModelsApi(this._dio);

  final Dio _dio;

  Future<ModelsPage> list({required int page, int perPage = 20}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/models',
      queryParameters: {'page': page, 'per_page': perPage},
    );
    final body = response.data!;
    final meta = body['meta'] as Map<String, dynamic>;

    return ModelsPage(
      items: [
        for (final item in body['data'] as List<dynamic>)
          HomeModel.fromJson(item as Map<String, dynamic>),
      ],
      currentPage: meta['current_page'] as int,
      lastPage: meta['last_page'] as int,
      total: meta['total'] as int,
    );
  }

  Future<HomeModel> show(int id) async {
    final response = await _dio.get<Map<String, dynamic>>('/models/$id');

    return HomeModel.fromJson(response.data!['data'] as Map<String, dynamic>);
  }

  /// A short-lived signed URL for the GLB, with its size and checksum.
  Future<DownloadLink> downloadLink(int id, {bool hd = false}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/models/$id/download',
      queryParameters: hd ? const {'variant': 'hd'} : null,
    );

    return DownloadLink.fromJson(
      response.data!['data'] as Map<String, dynamic>,
    );
  }
}
