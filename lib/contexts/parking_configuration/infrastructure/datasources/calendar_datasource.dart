import 'package:dio/dio.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/dto/calendar_event_dto.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';

/// Origen remoto del calendario del campus (HTTP o mock).
abstract interface class CalendarRemoteDataSource {
  /// `GET /calendar-events?from=&to=` (sin los eventos cancelados).
  Future<List<CalendarEventDto>> list({
    required DateTime from,
    required DateTime to,
  });

  /// `POST /calendar-events`.
  Future<CalendarEventDto> create(NewCalendarEventDto request);

  /// `PATCH /calendar-events/{id}` con `status: CANCELLED`.
  Future<void> cancel(CalendarEventId id);
}

/// `/calendar-events` (contrato REST canónico). Traduce los campos del
/// servidor (`startAt`, `endAt`, `parkingLotId`, `cancelledAt`) a los DTO de
/// la app.
class CalendarHttpDataSource implements CalendarRemoteDataSource {
  const CalendarHttpDataSource(this._dio);

  final Dio _dio;

  static CalendarEventDto _event(Object? item) {
    if (item is! Map<String, dynamic>) {
      throw const ParseException('Un evento no es un objeto.');
    }
    final id = item['id'];
    final type = item['type'];
    final name = item['name'];
    final startAt = item['startAt'];
    final endAt = item['endAt'];
    if (id is! int ||
        type is! String ||
        name is! String ||
        startAt is! String ||
        endAt is! String) {
      throw const ParseException('Un evento está incompleto.');
    }
    return CalendarEventDto(
      id: id,
      type: type,
      name: name,
      // Sin impacto, el mapper aplica su valor por omisión.
      impact: item['impact'] as String? ?? '',
      startsAt: DateTime.parse(startAt),
      endsAt: DateTime.parse(endAt),
      lotId: item['parkingLotId'] as int?,
      zoneId: item['zoneId'] as int?,
    );
  }

  @override
  Future<List<CalendarEventDto>> list({
    required DateTime from,
    required DateTime to,
  }) async {
    final response = await _dio.get<Object?>(
      '/calendar-events',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    final data = response.data;
    if (data is! List) {
      throw const ParseException('El calendario no es una lista.');
    }
    return [
      for (final item in data)
        if (item is! Map<String, dynamic> || item['cancelledAt'] == null)
          _event(item),
    ];
  }

  @override
  Future<CalendarEventDto> create(NewCalendarEventDto request) async {
    final response = await _dio.post<Object?>(
      '/calendar-events',
      data: {
        if (request.lotId != null) 'parkingLotId': request.lotId,
        if (request.zoneId != null) 'zoneId': request.zoneId,
        'name': request.name,
        'startAt': request.startsAt.toUtc().toIso8601String(),
        'endAt': request.endsAt.toUtc().toIso8601String(),
        'type': request.type,
        'impact': request.impact,
      },
    );
    return _event(response.data);
  }

  @override
  Future<void> cancel(CalendarEventId id) async {
    await _dio.patch<Object?>(
      '/calendar-events/${id.value}',
      data: const {'status': 'CANCELLED'},
    );
  }
}
