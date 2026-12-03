// US22, S1: the export sheet offers only CSV, the one format the backend
// generates (PDF answers 422).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quadrapp_mobile/composition/analytics/export_report_sheet.dart';
import 'package:quadrapp_mobile/contexts/analytics/analytics.dart';
import 'package:quadrapp_mobile/core/result/result.dart';

import '../../helpers/pump_screen.dart';

void main() {
  testWidgets('offers only CSV and exports with the CSV format', (
    tester,
  ) async {
    final formats = <ReportFormat>[];
    final range = AnalyticsRange.of(
      DateTime.utc(2026, 11, 1, 5),
      DateTime.utc(2026, 12, 1, 5),
    )!;
    ReportDelivery? delivery;

    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => delivery = await showExportReportSheet(
              context,
              lotName: 'Monterrico',
              today: DateTime(2026, 12),
              rangeOf: (_) => range,
              onExport:
                  ({
                    required range,
                    required sections,
                    required format,
                  }) async {
                    formats.add(format);
                    return const Success(
                      ReportDelivery(sentTo: 'p***@upc.edu.pe'),
                    );
                  },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Export report'), findsOneWidget);
    expect(find.text('PDF'), findsNothing);
    expect(find.text('CSV'), findsOneWidget);

    await tester.ensureVisible(find.text('Export'));
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();

    expect(formats, [ReportFormat.csv]);
    expect(delivery?.sentTo, 'p***@upc.edu.pe');
  });
}
