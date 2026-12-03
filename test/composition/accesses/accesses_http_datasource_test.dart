// US19, US29: the vehicle accesses overview is composed from the canonical
// routes the backend serves (lot, its accesses and the lot overview).
import 'package:flutter_test/flutter_test.dart';
import 'package:quadrapp_mobile/composition/accesses/accesses_overview_remote_datasource.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';

import '../../helpers/fake_http_adapter.dart';

void main() {
  group('AccessesOverviewHttpDataSource', () {
    test('composes GET /parking-lots/{id}, /parking-lots/{id}/accesses and '
        '/parking-lots/{id}/overview', () async {
      final adapter = FakeHttpAdapter((options) {
        return switch (options.path) {
          '/parking-lots/7' => jsonResponse({
            'id': 7,
            'name': 'Sede Monterrico',
            'opensAt': '07:00:00',
            'closesAt': '22:30:00',
            'saturationThresholdPct': 90,
            'staleAfterSeconds': 120,
          }),
          '/parking-lots/7/accesses' => jsonResponse([
            {
              'id': 1,
              'parkingLotId': 7,
              'name': 'Puerta 1',
              'type': 'ENTRY',
              'flowCountingEnabled': true,
            },
            {
              'id': 2,
              'parkingLotId': 7,
              'name': 'Puerta 2',
              'type': 'EXIT',
              'flowCountingEnabled': false,
            },
          ]),
          '/parking-lots/7/overview' => jsonResponse({
            'lotId': 7,
            'capacity': 200,
            'free': 40,
            'occupied': 150,
            'unknown': 10,
            'flow': {'entries': 12, 'exits': 8, 'windowMin': 15},
            'saturation': null,
            'consolidatedAt': '2026-12-01T15:00:00Z',
            'serverTime': '2026-12-01T15:00:30Z',
            'staleAfterSeconds': 120,
            'stale': false,
            'unavailable': ['saturation'],
          }),
          _ => jsonResponse({'message': 'not found'}, status: 404),
        };
      });

      final dto = await AccessesOverviewHttpDataSource(
        dioWith(adapter),
      ).fetch(const LotId(7));

      expect(
        {for (final r in adapter.requests) '${r.method} ${r.path}'},
        {
          'GET /parking-lots/7',
          'GET /parking-lots/7/accesses',
          'GET /parking-lots/7/overview',
        },
      );
      for (final request in adapter.requests) {
        expect(request.queryParameters, isEmpty);
      }
      expect(dto.lotId, 7);
      expect(dto.settings.opensAt, '07:00:00');
      expect(dto.settings.closesAt, '22:30:00');
      expect(dto.settings.saturationThresholdPct, 90);
      expect(
        (dto.flow?.entries, dto.flow?.exits, dto.flow?.windowMin),
        (12, 8, 15),
      );
      expect(dto.flow?.series, isEmpty);
      expect(
        [
          for (final a in dto.accesses)
            (a.id, a.name, a.type, a.flowCountingEnabled, a.status),
        ],
        [
          (1, 'Puerta 1', 'ENTRY', true, 'OPERATIONAL'),
          (2, 'Puerta 2', 'EXIT', false, 'NOT_COUNTING'),
        ],
      );
      // Without `flow.accesses` there is no per-access count.
      expect(
        [for (final a in dto.accesses) (a.entries, a.exits)],
        [(null, null), (null, null)],
      );
      expect(dto.consolidatedAt, DateTime.utc(2026, 12, 1, 15));
      expect(dto.serverTime, DateTime.utc(2026, 12, 1, 15, 0, 30));
      expect(dto.staleAfterSeconds, 120);
      expect(dto.stale, isFalse);
      expect(dto.unavailable, isEmpty);
    });

    test(
      'fills each access with its entries and exits from '
      'overview.flow.accesses; a counting access missing there has 0',
      () async {
        final adapter = FakeHttpAdapter((options) {
          return switch (options.path) {
            '/parking-lots/7' => jsonResponse({
              'id': 7,
              'saturationThresholdPct': 90,
            }),
            '/parking-lots/7/accesses' => jsonResponse([
              {
                'id': 1,
                'name': 'Puerta 1',
                'type': 'ENTRY',
                'flowCountingEnabled': true,
              },
              {
                'id': 2,
                'name': 'Puerta 2',
                'type': 'BIDIRECTIONAL',
                'flowCountingEnabled': true,
              },
              {
                'id': 3,
                'name': 'Puerta 3',
                'type': 'EXIT',
                'flowCountingEnabled': false,
              },
            ]),
            _ => jsonResponse({
              'lotId': 7,
              'flow': {
                'entries': 12,
                'exits': 8,
                'windowMin': 15,
                'accesses': [
                  {'accessId': 1, 'entries': 9, 'exits': 0},
                  {'accessId': 99, 'entries': 3, 'exits': 8},
                ],
              },
              'consolidatedAt': '2026-12-01T15:00:00Z',
              'serverTime': '2026-12-01T15:00:30Z',
              'staleAfterSeconds': 120,
              'stale': false,
              'unavailable': <Object>[],
            }),
          };
        });

        final dto = await AccessesOverviewHttpDataSource(
          dioWith(adapter),
        ).fetch(const LotId(7));

        expect(
          [for (final a in dto.accesses) (a.id, a.entries, a.exits)],
          [(1, 9, 0), (2, 0, 0), (3, null, null)],
        );
      },
    );

    test('reports the flow as unavailable when the overview says so', () async {
      final adapter = FakeHttpAdapter((options) {
        return switch (options.path) {
          '/parking-lots/7' => jsonResponse({
            'id': 7,
            'opensAt': null,
            'closesAt': null,
            'saturationThresholdPct': 85,
          }),
          '/parking-lots/7/accesses' => jsonResponse(<Object>[]),
          _ => jsonResponse({
            'lotId': 7,
            'flow': null,
            'consolidatedAt': '2026-12-01T15:00:00Z',
            'serverTime': '2026-12-01T15:00:30Z',
            'staleAfterSeconds': 60,
            'stale': true,
            'unavailable': ['flow'],
          }),
        };
      });

      final dto = await AccessesOverviewHttpDataSource(
        dioWith(adapter),
      ).fetch(const LotId(7));

      expect(dto.flow, isNull);
      expect(dto.unavailable, ['flow']);
      expect(dto.stale, isTrue);
      expect(dto.settings.opensAt, isNull);
    });
  });
}
