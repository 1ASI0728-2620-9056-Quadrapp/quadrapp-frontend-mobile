import 'package:quadrapp_mobile/contexts/notifications/infrastructure/dto/notification_dtos.dart';
import 'package:quadrapp_mobile/core/identifiers/identifiers.dart';

/// Origen remoto de las suscripciones (HTTP o mock): mismos errores, mismos
/// formatos, mismas garantías.
abstract interface class AlertSubscriptionRemoteDataSource {
  /// `GET /notification-subscriptions`.
  Future<List<AlertSubscriptionDto>> list();

  /// `POST /notification-subscriptions`.
  Future<AlertSubscriptionDto> create(AlertSubscriptionRequestDto request);

  /// `DELETE /notification-subscriptions/{id}`: la baja definitiva. No hay
  /// `PATCH`: para cambiar una franja se elimina y se crea de nuevo.
  Future<void> remove(AlertSubscriptionId id);
}

/// Origen remoto de las preferencias (HTTP o mock).
abstract interface class NotificationPreferencesRemoteDataSource {
  /// `GET /notification-preferences`.
  Future<NotificationPreferencesDto> get();

  /// `PUT /notification-preferences`.
  Future<NotificationPreferencesDto> save(NotificationPreferencesDto dto);
}

/// Origen remoto de los tokens de dispositivo (HTTP o mock).
abstract interface class DeviceTokenRemoteDataSource {
  /// `POST /device-tokens`.
  Future<void> register(DeviceTokenRequestDto request);

  /// `DELETE /device-tokens/{token}`, sin cuerpo. No requiere sesión: el
  /// token es el secreto (docs/07).
  Future<void> unregister(String token);
}
