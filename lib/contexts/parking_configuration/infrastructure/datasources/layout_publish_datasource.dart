import 'package:dio/dio.dart';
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

/// El borrador tiene cambios que el servidor todavía no permite aplicar
/// (editar o deshabilitar espacios existentes, o crear uno deshabilitado).
class UnsupportedLayoutChangeException implements Exception {
  const UnsupportedLayoutChangeException();

  @override
  String toString() =>
      'El servidor todavía no permite editar ni deshabilitar espacios '
      'existentes; publica solo zonas y espacios nuevos.';
}

/// Publica sobre el contrato REST canónico: el servidor publica las zonas,
/// niveles y espacios que ya tiene, así que primero crea lo nuevo del
/// borrador (`POST /parking-lots/{id}/zones`, `POST /zones/{id}/levels`,
/// `POST /levels/{id}/spaces`) y luego envía
/// `POST /parking-lots/{id}/layout/publications` sin cuerpo.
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
    if (request.updatedSpaces.isNotEmpty ||
        request.disabledSpaceIds.isNotEmpty ||
        request.newSpaces.any((space) => !space.active)) {
      throw const UnsupportedLayoutChangeException();
    }
    final lot = '/parking-lots/${lotId.value}';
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
      await _create(
        '/levels/$levelId/spaces',
        {'label': space.label, 'type': space.type},
        'El espacio',
      );
    }
    final layout = await _post(
      '$lot/layout/publications',
      null,
      'La publicación',
    );
    final version = layout['layoutVersion'];
    if (version is! int) {
      throw const ParseException('La publicación no devolvió su versión.');
    }
    return PublishLayoutResponseDto(version: version);
  }
}
