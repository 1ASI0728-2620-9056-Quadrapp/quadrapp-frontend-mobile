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
/// Los conteos por acceso salen de `flow.accesses` (`[{accessId, entries,
/// exits}]`, la misma ventana que el total): un acceso que cuenta flujo y no
/// figura ahí tuvo 0; uno que no cuenta flujo queda sin conteo. El servidor
/// no da la serie por minuto.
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

  /// Entradas y salidas por id de acceso, o `null` si el servidor no las da.
  static Map<int, (int, int)>? _perAccess(Object? flow) {
    if (flow is! Map<String, dynamic>) return null;
    final items = flow['accesses'];
    if (items == null) return null;
    if (items is! List) {
      throw const ParseException('Los conteos por acceso no son una lista.');
    }
    const what = 'Un conteo por acceso';
    final counts = <int, (int, int)>{};
    for (final item in items) {
      final count = _object(item, what);
      counts[_int(count, 'accessId', what)] = (
        _int(count, 'entries', what),
        _int(count, 'exits', what),
      );
    }
    return counts;
  }

  static VehicleAccessDto _access(
    Object? item,
    Map<int, (int, int)>? perAccess,
  ) {
    final json = _object(item, 'Un acceso');
    final name = json['name'];
    final type = json['type'];
    if (name is! String || type is! String) {
      throw const ParseException('Un acceso está incompleto.');
    }
    final counting = json['flowCountingEnabled'] == true;
    final id = _int(json, 'id', 'Un acceso');
    final counts = counting && perAccess != null
        ? perAccess[id] ?? (0, 0)
        : null;
    return VehicleAccessDto(
      id: id,
      name: name,
      type: type,
      flowCountingEnabled: counting,
      status: counting ? 'OPERATIONAL' : 'NOT_COUNTING',
      entries: counts?.$1,
      exits: counts?.$2,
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
    final perAccess = _perAccess(flow);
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
      accesses: [
        for (final item in accesses) _access(item, perAccess),
      ],
      consolidatedAt: _instant(overview, 'consolidatedAt'),
      serverTime: _instant(overview, 'serverTime'),
      staleAfterSeconds: _int(overview, 'staleAfterSeconds', 'La consola'),
      stale: overview['stale'] == true,
      unavailable: unavailable,
    );
  }
}
