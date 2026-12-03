import 'package:dio/dio.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/datasources/backend_json.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/datasources/parking_lot_http_datasource.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/dto/publish_layout_dto.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';

/// Origen remoto de la publicación de la distribución (HTTP o mock).
// ignore: one_member_abstracts
abstract interface class LayoutPublishRemoteDataSource {
  /// Crea lo nuevo del borrador y publica la distribución
  /// (`POST /parking-lots/{lotId}/layout/publications`).
  Future<PublishLayoutResponseDto> publish(
    LotId lotId,
    PublishLayoutRequestDto request,
  );
}

/// La distribución publicada ya no es la versión sobre la que se armó el
/// borrador: otra persona publicó antes.
class LayoutVersionConflictException implements Exception {
  const LayoutVersionConflictException();

  @override
  String toString() =>
      'El layout cambió desde que empezaste a editarlo. Recarga para ver la '
      'versión actual.';
}

/// Publica sobre el contrato REST canónico: el servidor publica las zonas,
/// niveles y espacios que ya tiene, así que:
/// 1. comprueba que la versión publicada (`GET /parking-lots/{id}`) sea la
///    del borrador; si no, se detiene sin cambiar nada
///    ([LayoutVersionConflictException]);
/// 2. crea lo nuevo del borrador (`POST /parking-lots/{id}/zones`,
///    `POST /zones/{id}/levels`, `POST /levels/{id}/spaces`);
/// 3. aplica las ediciones y bajas de espacios (`PATCH /spaces/{id}` con
///    `{label, type}` o `{active: false}`); un espacio nuevo deshabilitado se
///    crea y luego se deshabilita;
/// 4. envía `POST /parking-lots/{id}/layout/publications` con
///    `{baseVersion}`, y el servidor responde 409 si otra persona publicó
///    entretanto.
///
/// La app muestra la versión 0 del servidor (nunca publicada) como la 1
/// ([effectiveLayoutVersion]), así que `baseVersion` lleva la versión tal como
/// la da el servidor.
class LayoutPublishHttpDataSource implements LayoutPublishRemoteDataSource {
  const LayoutPublishHttpDataSource(this._dio);

  final Dio _dio;

  Future<Map<String, dynamic>> _post(
    String path,
    Object? body,
    String what,
  ) async {
    final response = await _dio.post<Object?>(path, data: body);
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw ParseException('$what no devolvió un objeto.');
    }
    return data;
  }

  Future<void> _patchSpace(int spaceId, Map<String, Object?> body) =>
      _dio.patch<Object?>('/spaces/$spaceId', data: body);

  /// La versión publicada según el servidor, sin la corrección de la app.
  Future<int> _publishedVersion(String lot) async => backendInt(
    backendObject((await _dio.get<Object?>(lot)).data, 'El estacionamiento'),
    'layoutVersion',
  );

  Future<int> _create(
    String path,
    Map<String, Object?> body,
    String what,
  ) async {
    final id = (await _post(path, body, what))['id'];
    if (id is! int) throw ParseException('$what no devolvió su id.');
    return id;
  }

  @override
  Future<PublishLayoutResponseDto> publish(
    LotId lotId,
    PublishLayoutRequestDto request,
  ) async {
    final lot = '/parking-lots/${lotId.value}';
    final published = await _publishedVersion(lot);
    if (effectiveLayoutVersion(published) != request.baseVersion) {
      throw const LayoutVersionConflictException();
    }
    final levelByZoneKey = <String, int>{};
    for (final zone in request.newZones) {
      final zoneId = await _create('$lot/zones', {
        'name': zone.name,
      }, 'La zona');
      levelByZoneKey[zone.key] = await _create(
        '/zones/$zoneId/levels',
        {'name': zone.levelName},
        'El nivel',
      );
    }
    for (final space in request.newSpaces) {
      final levelId = space.levelId ?? levelByZoneKey[space.zoneKey];
      if (levelId == null) {
        throw ParseException('El espacio ${space.label} no tiene nivel.');
      }
      final spaceId = await _create(
        '/levels/$levelId/spaces',
        {'label': space.label, 'type': space.type},
        'El espacio',
      );
      if (!space.active) await _patchSpace(spaceId, {'active': false});
    }
    for (final space in request.updatedSpaces) {
      await _patchSpace(space.spaceId, {
        'label': space.label,
        'type': space.type,
      });
    }
    for (final spaceId in request.disabledSpaceIds) {
      await _patchSpace(spaceId, {'active': false});
    }
    final layout = await _post(
      '$lot/layout/publications',
      {'baseVersion': published},
      'La publicación',
    );
    final version = layout['layoutVersion'];
    if (version is! int) {
      throw const ParseException('La publicación no devolvió su versión.');
    }
    return PublishLayoutResponseDto(version: version);
  }
}
