// US19, US29
import 'package:dio/dio.dart';
import 'package:quadrapp_mobile/composition/accesses/accesses_overview_dto.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';

/// Origen remoto de los accesos vehiculares (HTTP o mock).
// ignore: one_member_abstracts
abstract interface class AccessesOverviewRemoteDataSource {
  /// La vista de accesos de un estacionamiento.
  Future<AccessesOverviewDto> fetch(LotId lotId);
}

/// Compone la vista con las rutas del contrato REST canónico:
/// `GET /parking-lots/{id}` (horario y umbral), `GET /parking-lots/{id}/accesses`
/// (los accesos) y `GET /parking-lots/{id}/overview` (flujo y frescura).
///
/// El servidor no da conteos por acceso ni la serie por minuto: un acceso que
/// cuenta flujo se muestra operativo, uno que no, sin conteo.
class AccessesOverviewHttpDataSource
    implements AccessesOverviewRemoteDataSource {
  const AccessesOverviewHttpDataSource(this._dio);

  final Dio _dio;

  /// La única sección opcional de la consola que esta vista muestra.
  static const String _flowSection = 'flow';

  Future<Object?> _get(String path) async =>
      (await _dio.get<Object?>(path)).data;

  static Map<String, dynamic> _object(Object? data, String what) {
    if (data is! Map<String, dynamic>) {
      throw ParseException('$what no es un objeto.');
    }
    return data;
  }

  static int _int(Map<String, dynamic> json, String key, String what) {
    final value = json[key];
    if (value is! int) throw ParseException('$what no tiene $key.');
    return value;
  }

  static DateTime _instant(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String) throw ParseException('La consola no tiene $key.');
    return DateTime.parse(value);
  }

  static VehicleAccessDto _access(Object? item) {
    final json = _object(item, 'Un acceso');
    final name = json['name'];
    final type = json['type'];
    if (name is! String || type is! String) {
      throw const ParseException('Un acceso está incompleto.');
    }
    final counting = json['flowCountingEnabled'] == true;
    return VehicleAccessDto(
      id: _int(json, 'id', 'Un acceso'),
      name: name,
      type: type,
      flowCountingEnabled: counting,
      status: counting ? 'OPERATIONAL' : 'NOT_COUNTING',
    );
  }

  @override
  Future<AccessesOverviewDto> fetch(LotId lotId) async {
    final base = '/parking-lots/${lotId.value}';
    final responses = await Future.wait([
      _get(base),
      _get('$base/accesses'),
      _get('$base/overview'),
    ]);
    final lot = _object(responses[0], 'El estacionamiento');
    final accesses = responses[1];
    if (accesses is! List) {
      throw const ParseException('Los accesos no son una lista.');
    }
    final overview = _object(responses[2], 'La consola');
    final rawUnavailable = overview['unavailable'];
    final unavailable = [
      if (rawUnavailable is List && rawUnavailable.contains(_flowSection))
        _flowSection,
    ];
    final flow = overview['flow'];
    return AccessesOverviewDto(
      lotId: _int(lot, 'id', 'El estacionamiento'),
      settings: AccessSettingsDto(
        saturationThresholdPct: _int(
          lot,
          'saturationThresholdPct',
          'El estacionamiento',
        ),
        opensAt: lot['opensAt'] as String?,
        closesAt: lot['closesAt'] as String?,
      ),
      flow: flow is Map<String, dynamic>
          ? AccessFlowDto(
              entries: _int(flow, 'entries', 'El flujo'),
              exits: _int(flow, 'exits', 'El flujo'),
              windowMin: _int(flow, 'windowMin', 'El flujo'),
            )
          : null,
      accesses: [for (final item in accesses) _access(item)],
      consolidatedAt: _instant(overview, 'consolidatedAt'),
      serverTime: _instant(overview, 'serverTime'),
      staleAfterSeconds: _int(overview, 'staleAfterSeconds', 'La consola'),
      stale: overview['stale'] == true,
      unavailable: unavailable,
    );
  }
}
