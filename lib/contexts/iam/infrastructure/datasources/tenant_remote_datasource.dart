import 'dart:io' show HttpDate;

import 'package:dio/dio.dart';
import 'package:quadrapp_mobile/contexts/iam/infrastructure/dto/tenant_dtos.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';
import 'package:quadrapp_mobile/core/network/parse_exception.dart';

/// Origen remoto de la administración de la institución (HTTP o mock).
abstract interface class TenantRemoteDataSource {
  /// `GET /iam/institutions/{institutionId}/domains`.
  Future<List<InstitutionDomainDto>> domains();

  /// `POST /iam/institutions/{institutionId}/domains`.
  Future<InstitutionDomainDto> addDomain(AddDomainRequestDto request);

  /// `PATCH /iam/institutions/{institutionId}/domains/{domainId}` con
  /// `status: RETIRED` (el contrato no tiene `DELETE`).
  Future<void> removeDomain(InstitutionDomainId id);

  /// `GET /iam/institutions/{institutionId}/users` (solo roles de Operación).
  Future<TeamDto> team();

  /// `POST /iam/invitations`.
  Future<TeamMemberDto> invite(InvitationRequestDto request);
}

/// La administración de la institución sobre `/iam` (contrato REST canónico).
/// La institución es la de la sesión: [institutionId] la lee al llamar.
class TenantHttpDataSource implements TenantRemoteDataSource {
  const TenantHttpDataSource(this._dio, {required this.institutionId});

  final Dio _dio;

  /// La institución de la sesión vigente, o `null` sin sesión.
  final InstitutionId? Function() institutionId;

  static const Set<String> _operationRoles = {'ADMIN', 'OPERATOR'};

  String get _institution {
    final id = institutionId();
    if (id == null) throw StateError('No institution in the current session.');
    return '/iam/institutions/${id.value}';
  }

  static Map<String, dynamic> _object(Object? data, String what) {
    if (data is! Map<String, dynamic>) {
      throw ParseException('$what no es un objeto.');
    }
    return data;
  }

  static List<Map<String, dynamic>> _list(Object? data, String what) {
    if (data is! List) throw ParseException('$what no es una lista.');
    return [for (final item in data) _object(item, 'Un elemento de $what')];
  }

  static InstitutionDomainDto _domain(Map<String, dynamic> json) {
    final id = json['id'];
    final domain = json['domain'];
    if (id is! int || domain is! String) {
      throw const ParseException('Un dominio está incompleto.');
    }
    final verifiedAt = json['verifiedAt'];
    return InstitutionDomainDto(
      id: id,
      domain: domain,
      verifiedAt: json['verified'] == true && verifiedAt is String
          ? DateTime.parse(verifiedAt)
          : null,
    );
  }

  static TeamMemberDto _member(Map<String, dynamic> json) {
    final id = json['id'];
    final email = json['email'];
    final role = json['role'];
    final status = json['status'];
    if (id is! int ||
        email is! String ||
        role is! String ||
        status is! String) {
      throw const ParseException('Un integrante está incompleto.');
    }
    return TeamMemberDto(
      id: id,
      email: email,
      role: role,
      status: status,
      fullName: json['fullName'] as String?,
    );
  }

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

  @override
  Future<List<InstitutionDomainDto>> domains() async {
    final response = await _dio.get<Object?>('$_institution/domains');
    return [
      for (final item in _list(response.data, 'los dominios')) _domain(item),
    ];
  }

  @override
  Future<InstitutionDomainDto> addDomain(AddDomainRequestDto request) async {
    final response = await _dio.post<Object?>(
      '$_institution/domains',
      data: request.toJson(),
    );
    return _domain(_object(response.data, 'El dominio'));
  }

  @override
  Future<void> removeDomain(InstitutionDomainId id) async {
    await _dio.patch<Object?>(
      '$_institution/domains/${id.value}',
      data: const {'status': 'RETIRED'},
    );
  }

  @override
  Future<TeamDto> team() async {
    final response = await _dio.get<Object?>('$_institution/users');
    return TeamDto(
      serverTime: _serverTime(response),
      members: [
        for (final user in _list(response.data, 'los usuarios'))
          if (_operationRoles.contains(user['role'])) _member(user),
      ],
    );
  }

  @override
  Future<TeamMemberDto> invite(InvitationRequestDto request) async {
    final id = institutionId();
    if (id == null) throw StateError('No institution in the current session.');
    final response = await _dio.post<Object?>(
      '/iam/invitations',
      data: {'institutionId': id.value, ...request.toJson()},
    );
    return _member(_object(response.data, 'La invitación'));
  }
}
