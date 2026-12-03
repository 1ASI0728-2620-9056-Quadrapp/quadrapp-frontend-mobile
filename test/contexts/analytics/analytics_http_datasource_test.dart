// US21, US22, US34, TS11: the analytics HTTP datasource calls the canonical
// `/analytics/*?parkingLotId=` routes and adapts the backend resources.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quadrapp_mobile/contexts/analytics/infrastructure/datasources/analytics_http_datasource.dart';
import 'package:quadrapp_mobile/contexts/analytics/infrastructure/dto/analytics_dtos.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';

import '../../helpers/fake_http_adapter.dart';

final DateTime _from = DateTime.utc(2026, 12, 1, 5);
final DateTime _to = DateTime.utc(2026, 12, 2, 5);

Map<String, Object> _range() => {
  'parkingLotId': 7,
  'from': '2026-12-01T05:00:00.000Z',
  'to': '2026-12-02T05:00:00.000Z',
};

Object? _body(RequestOptions request) {
  final data = request.data;
  return data is String ? jsonDecode(data) : data;
}

void main() {
  group('AnalyticsHttpDataSource', () {
    test('occupancy reads GET /analytics/occupancy with parkingLotId and '
        'maps the buckets to points', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse(
          {
            'parkingLotId': 7,
            'zoneId': 3,
            'from': '2026-12-01T05:00:00Z',
            'to': '2026-12-02T05:00:00Z',
            'granularity': 'HOUR',
            'timeZone': 'America/Lima',
            'hasData': true,
            'buckets': [
              {
                'start': '2026-12-01T10:00:00',
                'averageOccupancyPct': 62.5,
                'peakOccupancyPct': 80,
                'samples': 12,
              },
            ],
          },
          headers: {
            'date': ['Tue, 01 Dec 2026 18:30:00 GMT'],
          },
        ),
      );

      final dto = await AnalyticsHttpDataSource(dioWith(adapter)).occupancy(
        lotId: const LotId(7),
        from: _from,
        to: _to,
        granularity: 'HOUR',
        zoneId: const ZoneId(3),
      );

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/analytics/occupancy');
      expect(request.queryParameters, {
        ..._range(),
        'granularity': 'HOUR',
        'zoneId': 3,
      });
      expect(request.data, isNull);
      expect(dto.granularity, 'HOUR');
      expect(dto.serverTime, DateTime.utc(2026, 12, 1, 18, 30));
      // S6: `start` is Lima wall time (UTC-5): 10:00 in Lima is 15:00 UTC,
      // whatever the phone's time zone.
      expect(dto.points.single.at, DateTime.utc(2026, 12, 1, 15));
      expect(dto.points.single.at.isUtc, isTrue);
      expect(dto.points.single.occupancyPct, 62.5);
    });

    test('peaks reads GET /analytics/peak-hours and maps each busiest hour '
        'once as a one-hour window', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({
          'parkingLotId': 7,
          'sufficientData': true,
          'daysWithData': 5,
          'peaks': [
            {
              'dayOfWeek': 'MONDAY',
              'hour': 9,
              'averageOccupancyPct': 91.5,
              'daysWithData': 1,
            },
            {
              'dayOfWeek': 'TUESDAY',
              'hour': 9,
              'averageOccupancyPct': 88,
              'daysWithData': 1,
            },
            {
              'dayOfWeek': 'FRIDAY',
              'hour': 23,
              'averageOccupancyPct': 70,
              'daysWithData': 1,
            },
          ],
          'profile': <Object>[],
        }),
      );

      final dto = await AnalyticsHttpDataSource(
        dioWith(adapter),
      ).peaks(lotId: const LotId(7), from: _from, to: _to);

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/analytics/peak-hours');
      expect(request.queryParameters, _range());
      expect(dto.sufficientData, isTrue);
      expect(
        [
          for (final p in dto.peaks)
            (p.startTime, p.endTime, p.avgOccupancyPct),
        ],
        [('09:00', '10:00', 91.5), ('23:00', '24:00', 70.0)],
      );
    });

    test('accuracy reads GET /analytics/prediction-accuracy and maps one '
        'result per model and horizon', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({
          'parkingLotId': 7,
          'accuracyMarginPct': 10,
          'computable': true,
          'models': [
            {
              'modelVersion': 'v3',
              'horizonMinutes': 30,
              'evaluatedForecasts': 40,
              'meanAbsoluteErrorPct': 6.2,
              'withinMarginPct': 84.5,
            },
            {
              'modelVersion': 'v3',
              'horizonMinutes': 60,
              'evaluatedForecasts': 0,
              'meanAbsoluteErrorPct': null,
              'withinMarginPct': null,
            },
          ],
        }),
      );

      final results = await AnalyticsHttpDataSource(
        dioWith(adapter),
      ).accuracy(lotId: const LotId(7), from: _from, to: _to);

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/analytics/prediction-accuracy');
      expect(request.queryParameters, _range());
      expect(results, hasLength(2));
      expect(results.first.modelVersion, 'v3');
      expect(results.first.horizon, 30);
      expect(results.first.computable, isTrue);
      expect(results.first.maePoints, 6.2);
      expect(results.first.withinMarginPct, 84.5);
      expect(results.last.horizon, 60);
      expect(results.last.computable, isFalse);
    });

    test('occupancy reads bucket starts as Lima wall time across days, '
        'independent of the device time zone', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({
          'granularity': 'DAY',
          'timeZone': 'America/Lima',
          'buckets': [
            {'start': '2026-12-01T00:00:00', 'averageOccupancyPct': 40},
            {'start': '2026-12-01T21:30:00', 'averageOccupancyPct': 50},
          ],
        }),
      );

      final dto = await AnalyticsHttpDataSource(dioWith(adapter)).occupancy(
        lotId: const LotId(7),
        from: _from,
        to: _to,
        granularity: 'DAY',
      );

      expect(
        [for (final p in dto.points) p.at],
        [
          DateTime.utc(2026, 12, 1, 5),
          DateTime.utc(2026, 12, 2, 2, 30),
        ],
      );
    });

    test(
      'occupancy rejects buckets in a time zone other than America/Lima',
      () async {
        final adapter = FakeHttpAdapter(
          (_) => jsonResponse({
            'granularity': 'HOUR',
            'timeZone': 'Europe/Madrid',
            'buckets': [
              {'start': '2026-12-01T10:00:00', 'averageOccupancyPct': 40},
            ],
          }),
        );

        await expectLater(
          AnalyticsHttpDataSource(dioWith(adapter)).occupancy(
            lotId: const LotId(7),
            from: _from,
            to: _to,
            granularity: 'HOUR',
          ),
          throwsA(isA<ParseException>()),
        );
      },
    );

    test('exportReport sends POST /analytics/reports with parkingLotId and '
        'UTC instants, and reads the 202 sentTo', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({'sentTo': 'p***@upc.edu.pe'}, status: 202),
      );

      final delivery = await AnalyticsHttpDataSource(dioWith(adapter))
          .exportReport(
            ReportRequestDto(
              lotId: 7,
              from: DateTime.utc(2026, 11, 1, 5),
              to: DateTime.utc(2026, 12, 1, 5),
              sections: const ['OCCUPANCY', 'ALERTS'],
              format: 'CSV',
            ),
          );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/analytics/reports');
      expect(_body(request), {
        'parkingLotId': 7,
        'from': '2026-11-01T05:00:00.000Z',
        'to': '2026-12-01T05:00:00.000Z',
        'sections': ['OCCUPANCY', 'ALERTS'],
        'format': 'CSV',
      });
      expect(delivery.sentTo, 'p***@upc.edu.pe');
    });
  });
}
