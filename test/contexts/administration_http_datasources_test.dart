// US17, US20, US30, US31, US35: the administration HTTP datasources call the
// canonical REST routes the backend serves and adapt its resources.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quadrapp_mobile/contexts/iam/infrastructure/datasources/tenant_remote_datasource.dart';
import 'package:quadrapp_mobile/contexts/iam/infrastructure/dto/tenant_dtos.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/domain/entities/layout_draft.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/datasources/calendar_datasource.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/datasources/layout_publish_datasource.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/dto/calendar_event_dto.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/dto/publish_layout_dto.dart';
import 'package:quadrapp_mobile/contexts/parking_configuration/infrastructure/repositories/layout_draft_repositories.dart';
import 'package:quadrapp_mobile/contexts/parking_sensing/infrastructure/datasources/problem_report_datasource.dart';
import 'package:quadrapp_mobile/contexts/parking_sensing/infrastructure/dto/problem_report_dto.dart';
import 'package:quadrapp_mobile/core/error/failure.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';

import '../helpers/fake_http_adapter.dart';

Object? _body(RequestOptions request) {
  final data = request.data;
  return data is String ? jsonDecode(data) : data;
}

Map<String, Object?> _user({
  required int id,
  required String role,
  String status = 'ACTIVE',
}) => {
  'id': id,
  'institutionId': 4,
  'email': 'user$id@upc.edu.pe',
  'fullName': 'User $id',
  'role': role,
  'status': status,
};

void main() {
  group('TenantHttpDataSource', () {
    TenantHttpDataSource source(FakeHttpAdapter adapter) =>
        TenantHttpDataSource(
          dioWith(adapter),
          institutionId: () => const InstitutionId(4),
        );

    test('domains reads GET /iam/institutions/{institutionId}/domains and '
        'keeps verifiedAt only for verified domains', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse([
          {
            'id': 1,
            'institutionId': 4,
            'domain': 'upc.edu.pe',
            'verified': true,
            'verifiedAt': '2026-11-01T12:00:00Z',
          },
          {
            'id': 2,
            'institutionId': 4,
            'domain': 'alumnos.upc.edu.pe',
            'verified': false,
            'verifiedAt': null,
          },
        ]),
      );

      final domains = await source(adapter).domains();

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/iam/institutions/4/domains');
      expect(request.queryParameters, isEmpty);
      expect(
        [for (final d in domains) d.domain],
        [
          'upc.edu.pe',
          'alumnos.upc.edu.pe',
        ],
      );
      expect(domains.first.verifiedAt, DateTime.utc(2026, 11, 1, 12));
      expect(domains.last.verifiedAt, isNull);
    });

    test('addDomain sends POST /iam/institutions/{institutionId}/domains '
        'with the domain', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({
          'id': 3,
          'institutionId': 4,
          'domain': 'docentes.upc.edu.pe',
          'verified': false,
        }, status: 201),
      );

      final domain = await source(
        adapter,
      ).addDomain(const AddDomainRequestDto(domain: 'docentes.upc.edu.pe'));

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/iam/institutions/4/domains');
      expect(_body(request), {'domain': 'docentes.upc.edu.pe'});
      expect(domain.id, 3);
      expect(domain.verifiedAt, isNull);
    });

    test('removeDomain retires the domain with PATCH '
        '/iam/institutions/{institutionId}/domains/{domainId}', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({
          'id': 3,
          'institutionId': 4,
          'domain': 'docentes.upc.edu.pe',
          'verified': false,
        }),
      );

      await source(adapter).removeDomain(const InstitutionDomainId(3));

      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/iam/institutions/4/domains/3');
      expect(_body(request), {'status': 'RETIRED'});
    });

    test('team reads GET /iam/institutions/{institutionId}/users and keeps '
        'only the operation roles', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse(
          [
            _user(id: 1, role: 'ADMIN'),
            _user(id: 2, role: 'DRIVER'),
            _user(id: 3, role: 'OPERATOR', status: 'INVITED'),
          ],
          headers: {
            'date': ['Tue, 01 Dec 2026 18:30:00 GMT'],
          },
        ),
      );

      final team = await source(adapter).team();

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/iam/institutions/4/users');
      expect(team.serverTime, DateTime.utc(2026, 12, 1, 18, 30));
      expect(
        [for (final m in team.members) (m.id, m.role, m.status)],
        [(1, 'ADMIN', 'ACTIVE'), (3, 'OPERATOR', 'INVITED')],
      );
      expect(team.members.first.fullName, 'User 1');
    });

    test('invite sends POST /iam/invitations with the institution, email '
        'and role', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse(
          _user(id: 9, role: 'OPERATOR', status: 'INVITED'),
          status: 201,
        ),
      );

      final member = await source(adapter).invite(
        const InvitationRequestDto(email: 'ops@upc.edu.pe', role: 'OPERATOR'),
      );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/iam/invitations');
      expect(_body(request), {
        'institutionId': 4,
        'email': 'ops@upc.edu.pe',
        'role': 'OPERATOR',
      });
      expect((member.id, member.status), (9, 'INVITED'));
    });
  });

  group('CalendarHttpDataSource', () {
    Map<String, Object?> event({
      required int id,
      String? cancelledAt,
      int? parkingLotId = 7,
    }) => {
      'id': id,
      'institutionId': 4,
      'parkingLotId': parkingLotId,
      'zoneId': null,
      'name': 'Exámenes finales',
      'startAt': '2026-12-10T13:00:00Z',
      'endAt': '2026-12-10T22:00:00Z',
      'type': 'EXAMS',
      'impact': 'HIGH',
      'cancelledAt': cancelledAt,
    };

    test('list reads GET /calendar-events?from&to and skips cancelled '
        'events', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse([
          event(id: 1),
          event(id: 2, cancelledAt: '2026-12-02T10:00:00Z'),
        ]),
      );

      final events = await CalendarHttpDataSource(dioWith(adapter)).list(
        from: DateTime.utc(2026, 12),
        to: DateTime.utc(2027),
      );

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/calendar-events');
      expect(request.queryParameters, {
        'from': '2026-12-01T00:00:00.000Z',
        'to': '2027-01-01T00:00:00.000Z',
      });
      final only = events.single;
      expect(only.id, 1);
      expect(only.lotId, 7);
      expect(only.startsAt, DateTime.utc(2026, 12, 10, 13));
      expect(only.endsAt, DateTime.utc(2026, 12, 10, 22));
      expect((only.type, only.impact), ('EXAMS', 'HIGH'));
    });

    test(
      'create sends POST /calendar-events with the canonical fields',
      () async {
        final adapter = FakeHttpAdapter(
          (_) => jsonResponse(event(id: 5), status: 201),
        );

        final created = await CalendarHttpDataSource(dioWith(adapter)).create(
          NewCalendarEventDto(
            type: 'EXAMS',
            name: 'Exámenes finales',
            impact: 'HIGH',
            startsAt: DateTime.utc(2026, 12, 10, 13),
            endsAt: DateTime.utc(2026, 12, 10, 22),
            lotId: 7,
          ),
        );

        final request = adapter.requests.single;
        expect(request.method, 'POST');
        expect(request.path, '/calendar-events');
        expect(_body(request), {
          'parkingLotId': 7,
          'name': 'Exámenes finales',
          'startAt': '2026-12-10T13:00:00.000Z',
          'endAt': '2026-12-10T22:00:00.000Z',
          'type': 'EXAMS',
          'impact': 'HIGH',
        });
        expect(created.id, 5);
      },
    );

    test(
      'cancel sends PATCH /calendar-events/{id} with status CANCELLED',
      () async {
        final adapter = FakeHttpAdapter(
          (_) =>
              jsonResponse(event(id: 5, cancelledAt: '2026-12-02T10:00:00Z')),
        );

        await CalendarHttpDataSource(
          dioWith(adapter),
        ).cancel(const CalendarEventId(5));

        final request = adapter.requests.single;
        expect(request.method, 'PATCH');
        expect(request.path, '/calendar-events/5');
        expect(_body(request), {'status': 'CANCELLED'});
      },
    );
  });

  group('ProblemReportHttpDataSource', () {
    test(
      'report sends POST /device-incidents with parkingLotId and details',
      () async {
        final adapter = FakeHttpAdapter(
          (_) => jsonResponse({
            'id': 31,
            'parkingLotId': 7,
            'deviceId': 12,
            'category': 'LOW_BATTERY',
            'details': 'Parpadea',
            'occurredAt': '2026-12-01T15:00:00Z',
            'open': true,
          }, status: 201),
        );

        final receipt = await ProblemReportHttpDataSource(dioWith(adapter))
            .report(
              const ProblemReportRequestDto(
                lotId: 7,
                category: 'LOW_BATTERY',
                deviceId: 12,
                detail: 'Parpadea',
              ),
            );

        final request = adapter.requests.single;
        expect(request.method, 'POST');
        expect(request.path, '/device-incidents');
        expect(_body(request), {
          'parkingLotId': 7,
          'deviceId': 12,
          'category': 'LOW_BATTERY',
          'details': 'Parpadea',
        });
        expect(receipt.id, 31);
        expect(receipt.detectedAt, DateTime.utc(2026, 12, 1, 15));
      },
    );
  });

  group('LayoutPublishHttpDataSource', () {
    /// Answers `GET /parking-lots/7` with [layoutVersion], creations with
    /// increasing ids, PATCHes with the space and the publication with
    /// version 4.
    FakeHttpAdapter publishAdapter({int layoutVersion = 3}) {
      var nextId = 100;
      return FakeHttpAdapter((options) {
        if (options.method == 'GET' && options.path == '/parking-lots/7') {
          return jsonResponse({'id': 7, 'layoutVersion': layoutVersion});
        }
        if (options.path.endsWith('/layout/publications')) {
          return jsonResponse({
            'parkingLotId': 7,
            'layoutVersion': 4,
            'zones': <Object>[],
            'accesses': <Object>[],
          }, status: 201);
        }
        if (options.method == 'PATCH') {
          return jsonResponse({'id': 1, 'label': 'A-05', 'active': true});
        }
        return jsonResponse({'id': nextId++}, status: 201);
      });
    }

    test('publish checks the version, creates the new zone, its level and '
        'the new spaces, then sends POST /parking-lots/{id}/layout/publications '
        'with the baseVersion', () async {
      final adapter = publishAdapter();

      final response = await LayoutPublishHttpDataSource(dioWith(adapter))
          .publish(
            const LotId(7),
            const PublishLayoutRequestDto(
              baseVersion: 3,
              newZones: [
                NewZoneDto(key: 'z1', name: 'Zona D', levelName: 'S1'),
              ],
              newSpaces: [
                PublishSpaceDto(
                  label: 'D-01',
                  type: 'STANDARD',
                  active: true,
                  zoneKey: 'z1',
                ),
                PublishSpaceDto(
                  label: 'A-20',
                  type: 'ACCESSIBLE',
                  active: true,
                  levelId: 2,
                ),
              ],
              updatedSpaces: [],
              disabledSpaceIds: [],
            ),
          );

      expect(
        [for (final r in adapter.requests) '${r.method} ${r.path}'],
        [
          'GET /parking-lots/7',
          'POST /parking-lots/7/zones',
          'POST /zones/100/levels',
          'POST /levels/101/spaces',
          'POST /levels/2/spaces',
          'POST /parking-lots/7/layout/publications',
        ],
      );
      expect(
        [for (final r in adapter.requests) _body(r)],
        [
          null,
          {'name': 'Zona D'},
          {'name': 'S1'},
          {'label': 'D-01', 'type': 'STANDARD'},
          {'label': 'A-20', 'type': 'ACCESSIBLE'},
          {'baseVersion': 3},
        ],
      );
      expect(response.version, 4);
    });

    test('publish sends PATCH /spaces/{id} for edited and disabled spaces, '
        'and disables a new inactive space after creating it', () async {
      final adapter = publishAdapter();

      final response = await LayoutPublishHttpDataSource(dioWith(adapter))
          .publish(
            const LotId(7),
            const PublishLayoutRequestDto(
              baseVersion: 3,
              newZones: [],
              newSpaces: [
                PublishSpaceDto(
                  label: 'A-21',
                  type: 'STANDARD',
                  active: false,
                  levelId: 2,
                ),
              ],
              updatedSpaces: [
                UpdatedSpaceDto(spaceId: 5, label: 'A-05', type: 'ACCESSIBLE'),
              ],
              disabledSpaceIds: [6],
            ),
          );

      expect(
        [for (final r in adapter.requests) '${r.method} ${r.path}'],
        [
          'GET /parking-lots/7',
          'POST /levels/2/spaces',
          'PATCH /spaces/100',
          'PATCH /spaces/5',
          'PATCH /spaces/6',
          'POST /parking-lots/7/layout/publications',
        ],
      );
      expect(
        [for (final r in adapter.requests) _body(r)],
        [
          null,
          {'label': 'A-21', 'type': 'STANDARD'},
          {'active': false},
          {'label': 'A-05', 'type': 'ACCESSIBLE'},
          {'active': false},
          {'baseVersion': 3},
        ],
      );
      expect(response.version, 4);
    });

    test('publish stops with a version conflict before creating anything '
        'when the layout changed since the draft started', () async {
      final adapter = publishAdapter(layoutVersion: 5);

      await expectLater(
        LayoutPublishHttpDataSource(dioWith(adapter)).publish(
          const LotId(7),
          const PublishLayoutRequestDto(
            baseVersion: 3,
            newZones: [
              NewZoneDto(key: 'z1', name: 'Zona D', levelName: 'S1'),
            ],
            newSpaces: [],
            updatedSpaces: [
              UpdatedSpaceDto(spaceId: 5, label: 'A-05', type: 'STANDARD'),
            ],
            disabledSpaceIds: [6],
          ),
        ),
        throwsA(isA<LayoutVersionConflictException>()),
      );
      expect(
        [for (final r in adapter.requests) '${r.method} ${r.path}'],
        ['GET /parking-lots/7'],
      );
    });

    test('publish sends the backend version when the lot was never '
        'published (layoutVersion 0 is shown as version 1)', () async {
      final adapter = publishAdapter(layoutVersion: 0);

      await LayoutPublishHttpDataSource(dioWith(adapter)).publish(
        const LotId(7),
        const PublishLayoutRequestDto(
          baseVersion: 1,
          newZones: [],
          newSpaces: [],
          updatedSpaces: [],
          disabledSpaceIds: [6],
        ),
      );

      expect(_body(adapter.requests.last), {'baseVersion': 0});
    });
  });

  group('LayoutPublisherImpl', () {
    const plan = PublishPlan(
      lotId: LotId(7),
      baseVersion: 3,
      newZones: [],
      newSpaces: [],
      editedSpaces: [],
      disabledSpaceIds: [SpaceId(6)],
    );

    test('a 409 from the publication is a version conflict', () async {
      final adapter = FakeHttpAdapter((options) {
        if (options.method == 'GET') {
          return jsonResponse({'id': 7, 'layoutVersion': 3});
        }
        if (options.path.endsWith('/layout/publications')) {
          return jsonResponse({
            'title': 'Conflict',
            'status': 409,
            'detail': 'The layout version changed.',
          }, status: 409);
        }
        return jsonResponse({'id': 6, 'active': false});
      });

      final result = await LayoutPublisherImpl(
        remote: LayoutPublishHttpDataSource(dioWith(adapter)),
      ).publish(plan);

      expect(result.failureOrNull, isA<ValidationFailure>());
    });

    test('a stale draft is a version conflict with a clear message', () async {
      final adapter = FakeHttpAdapter(
        (_) => jsonResponse({'id': 7, 'layoutVersion': 4}),
      );

      final result = await LayoutPublisherImpl(
        remote: LayoutPublishHttpDataSource(dioWith(adapter)),
      ).publish(plan);

      expect(
        result.failureOrNull,
        const ValidationFailure(
          'El layout cambió desde que empezaste a editarlo. Recarga para ver '
          'la versión actual.',
        ),
      );
      expect(adapter.requests, hasLength(1));
    });
  });
}
