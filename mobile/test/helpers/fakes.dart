import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';

const testUser = User(id: 2, name: 'Layla Haddad', email: 'layla@example.com');

HomeModel testModel(int id, {String? name}) => HomeModel(
  id: id,
  name: name ?? 'Model $id',
  description: 'Description of model $id',
  bedrooms: 3,
  areaSqm: 185,
  scaleNote: '1 unit = 1 metre',
  fileSize: 41943040,
  checksumSha256: 'checksum-$id',
);

Map<String, dynamic> modelJson(int id, {String? name}) => {
  'id': id,
  'name': name ?? 'Model $id',
  'description': 'Description of model $id',
  'bedrooms': 3,
  'area_sqm': 185,
  'scale_note': '1 unit = 1 metre',
  'file_size': 41943040,
  'checksum_sha256': 'checksum-$id',
  'is_large_for_ar': false,
  'thumbnail_url': null,
  'published_at': '2026-11-29T17:23:00+00:00',
  'updated_at': '2026-11-29T17:23:00+00:00',
};

Map<String, dynamic> pageJson(
  List<int> ids, {
  int page = 1,
  int lastPage = 1,
  int? total,
}) => {
  'data': [for (final id in ids) modelJson(id)],
  'meta': {
    'current_page': page,
    'last_page': lastPage,
    'total': total ?? ids.length,
  },
};

class InMemorySessionStorage implements SessionStorage {
  InMemorySessionStorage([this.session]);

  StoredSession? session;

  @override
  Future<StoredSession?> read() async => session;

  @override
  Future<void> write(StoredSession session) async => this.session = session;

  @override
  Future<void> clear() async => session = null;
}

typedef FakeHandler = FakeResponse Function(RequestOptions request);

class FakeResponse {
  const FakeResponse(this.status, this.body, {this.headers = const {}});

  final int status;
  final Object? body;
  final Map<String, List<String>> headers;
}

/// Answers Dio requests from a table of `METHOD /path` handlers, so tests
/// exercise the real client, interceptors and JSON parsing with no network.
class FakeApiAdapter implements HttpClientAdapter {
  final Map<String, FakeHandler> _handlers = {};
  final List<RequestOptions> requests = [];

  /// When set, every request fails as if the device were offline.
  bool offline = false;

  void on(String method, String path, FakeHandler handler) =>
      _handlers['$method $path'] = handler;

  void json(String method, String path, Object? body, {int status = 200}) =>
      on(method, path, (_) => FakeResponse(status, body));

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }

    final handler = _handlers['${options.method} ${options.uri.path}'];
    final response =
        handler?.call(options) ??
        const FakeResponse(404, {'message': 'Not found.', 'code': 'not_found'});

    return ResponseBody.fromString(
      response.body == null ? '' : jsonEncode(response.body),
      response.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...response.headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
