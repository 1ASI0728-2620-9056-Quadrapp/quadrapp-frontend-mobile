import 'dart:io' show HttpDate;

import 'package:dio/dio.dart';
import 'package:quadrapp_mobile/contexts/analytics/infrastructure/datasources/analytics_remote_datasource.dart';
import 'package:quadrapp_mobile/contexts/analytics/infrastructure/dto/analytics_dtos.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';
import 'package:quadrapp_mobile/core/time/app_time_formatter.dart';

/// `GET /analytics/occupancy`, `/analytics/peak-hours` y
/// `/analytics/prediction-accuracy` con `parkingLotId` (contrato REST
/// canónico) y `POST /analytics/reports`.
///
/// Traduce los recursos del servidor a los DTO de la app: los cubos de
/// ocupación a puntos, las franjas pico (día y hora) a ventanas de una hora y
/// el reporte de precisión a un resultado por modelo y horizonte.
class AnalyticsHttpDataSource implements AnalyticsRemoteDataSource {
  const AnalyticsHttpDataSource(this._dio);

  final Dio _dio;

  static Map<String, Object> _range(LotId lotId, DateTime from, DateTime to) =>
      {
        'parkingLotId': lotId.value,
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      };

  Future<Response<Object?>> _get(String path, Map<String, Object> query) =>
      _dio.get<Object?>(path, queryParameters: query);

  static Map<String, dynamic> _object(Object? data, String what) {
    if (data is! Map<String, dynamic>) {
      throw ParseException('$what no es un objeto.');
    }
    return data;
  }

  static List<Map<String, dynamic>> _objects(Object? data, String what) {
    if (data == null) return const [];
    if (data is! List) throw ParseException('$what no es una lista.');
    return [for (final item in data) _object(item, 'Un elemento de $what')];
  }

  static double? _number(Object? value) =>
      value is num ? value.toDouble() : null;

  /// La hora del servidor (cabecera `Date`) o, sin ella, la del teléfono.
  static DateTime _serverTime(Response<Object?> response) {
    final raw = response.headers.value('date');
    if (raw != null) {
      try {
        return HttpDate.parse(raw);
      } on FormatException {
        // Cabecera ilegible: se usa la hora local.
      }
    }
    return DateTime.now().toUtc();
  }

  /// La única zona horaria de la analítica que la app sabe leer.
  static const String _limaTimeZone = 'America/Lima';

  static String _clock(int hour) => '${hour.toString().padLeft(2, '0')}:00';

  @override
  Future<OccupancyHistoryDto> occupancy({
    required LotId lotId,
    required DateTime from,
    required DateTime to,
    required String granularity,
    ZoneId? zoneId,
  }) async {
    final response = await _get('/analytics/occupancy', {
      ..._range(lotId, from, to),
      'granularity': granularity,
      if (zoneId != null) 'zoneId': zoneId.value,
    });
    final data = _object(response.data, 'El historial de ocupación');
    final timeZone = data['timeZone'];
    if (timeZone != null && timeZone != _limaTimeZone) {
      throw const ParseException(
        'Zona horaria de la analítica no soportada.',
      );
    }
    final points = <OccupancyPointDto>[];
    for (final bucket in _objects(data['buckets'], 'los cubos')) {
      final start = bucket['start'];
      final pct = _number(bucket['averageOccupancyPct']);
      if (start is! String || pct == null) {
        throw const ParseException('Un cubo de ocupación está incompleto.');
      }
      // El servidor da la hora de pared de Lima (`timeZone`) sin desfase:
      // se convierte a UTC sin pasar por la zona del teléfono.
      points.add(
        OccupancyPointDto(
          at: AppTimeFormatter.parseLimaWallTime(start),
          occupancyPct: pct,
        ),
      );
    }
    return OccupancyHistoryDto(
      serverTime: _serverTime(response),
      granularity: data['granularity'] as String? ?? granularity,
      points: points,
    );
  }

  @override
  Future<PeakHoursDto> peaks({
    required LotId lotId,
    required DateTime from,
    required DateTime to,
  }) async {
    final response = await _get(
      '/analytics/peak-hours',
      _range(lotId, from, to),
    );
    final data = _object(response.data, 'Las horas pico');
    final seen = <int>{};
    final windows = <PeakWindowDto>[];
    // Las franjas llegan de la más concurrida a la menos; una hora que se
    // repite en otro día ya está representada por la primera.
    for (final slot in _objects(data['peaks'], 'las horas pico')) {
      final hour = slot['hour'];
      final pct = _number(slot['averageOccupancyPct']);
      if (hour is! int || pct == null) {
        throw const ParseException('Una franja pico está incompleta.');
      }
      if (!seen.add(hour)) continue;
      windows.add(
        PeakWindowDto(
          startTime: _clock(hour),
          endTime: _clock(hour + 1),
          avgOccupancyPct: pct,
        ),
      );
    }
    return PeakHoursDto(
      sufficientData: data['sufficientData'] == true,
      peaks: windows,
    );
  }

  @override
  Future<List<AccuracyResultDto>> accuracy({
    required LotId lotId,
    required DateTime from,
    required DateTime to,
  }) async {
    final response = await _get(
      '/analytics/prediction-accuracy',
      _range(lotId, from, to),
    );
    final data = _object(response.data, 'La precisión del pronóstico');
    final computable = data['computable'] == true;
    return [
      for (final model in _objects(data['models'], 'los modelos'))
        _accuracy(model, computable: computable),
    ];
  }

  static AccuracyResultDto _accuracy(
    Map<String, dynamic> model, {
    required bool computable,
  }) {
    final version = model['modelVersion'];
    final horizon = model['horizonMinutes'];
    if (version is! String || horizon is! int) {
      throw const ParseException('Un resultado de precisión está incompleto.');
    }
    final evaluated = model['evaluatedForecasts'];
    return AccuracyResultDto(
      modelVersion: version,
      horizon: horizon,
      computable: computable && evaluated is int && evaluated > 0,
      maePoints: _number(model['meanAbsoluteErrorPct']),
      withinMarginPct: _number(model['withinMarginPct']),
    );
  }

  @override
  Future<ReportDeliveryDto> exportReport(ReportRequestDto request) async {
    final response = await _dio.post<Object?>(
      '/analytics/reports',
      data: request.toJson(),
    );
    return ReportDeliveryDto.fromJson(
      _object(response.data, 'La respuesta del reporte'),
    );
  }
}
