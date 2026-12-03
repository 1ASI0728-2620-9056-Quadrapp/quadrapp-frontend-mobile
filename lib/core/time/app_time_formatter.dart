import 'package:intl/intl.dart';

/// Único lugar que conoce la zona horaria de la app: `America/Lima`.
///
/// Las fechas del dominio son `DateTime` en UTC y solo se convierten aquí. Lima
/// está en UTC−5 sin horario de verano, así que se usa un desfase fijo, sin un
/// paquete de zonas horarias. Si la regla cambia, solo se modifica este
/// archivo.
class AppTimeFormatter {
  const AppTimeFormatter();

  /// Desfase de Lima respecto de UTC.
  static const Duration limaOffset = Duration(hours: -5);

  /// La hora de pared de Lima como un `DateTime` "sin zona" (marcado UTC solo
  /// para que `intl` no lo vuelva a convertir).
  DateTime toLima(DateTime instant) => instant.toUtc().add(limaOffset);

  /// El instante (UTC) de una hora de pared de Lima sin desfase, por ejemplo
  /// `2026-12-01T10:00:00` (las 15:00 UTC). Se leen sus campos, no la zona
  /// del teléfono. Un texto con desfase o `Z` ya es un instante y se respeta.
  static DateTime parseLimaWallTime(String raw) {
    final parsed = DateTime.parse(raw);
    if (parsed.isUtc) return parsed;
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
      parsed.microsecond,
    ).subtract(limaOffset);
  }

  /// Hora del día, por ejemplo "8:42 AM" o "8:42".
  String formatTime(DateTime instant, String locale) =>
      DateFormat.jm(locale).format(toLima(instant));

  /// Día y mes, por ejemplo "Sep 28" o "28 sept".
  String formatDayMonth(DateTime instant, String locale) =>
      DateFormat.MMMd(locale).format(toLima(instant));

  /// Fecha y hora, por ejemplo "Sep 28, 8:42 AM".
  String formatDateTime(DateTime instant, String locale) =>
      DateFormat.MMMd(locale).add_jm().format(toLima(instant));

  /// Día de la semana y fecha, por ejemplo "Saturday, October 3" o "sábado,
  /// 3 de octubre".
  String formatLongDate(DateTime instant, String locale) =>
      DateFormat.MMMMEEEEd(locale).format(toLima(instant));

  /// Cuenta regresiva como minutos y segundos ("0:45", "1:05"). Los segundos
  /// se redondean hacia arriba: nunca muestra "0:00" mientras queda tiempo.
  String formatCountdown(Duration remaining) {
    final total = remaining.isNegative
        ? 0
        : (remaining.inMilliseconds / 1000).ceil();
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
