import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quadrapp_mobile/contexts/iam/presentation/widgets/auth_failure_text.dart';
import 'package:quadrapp_mobile/core/error/failure.dart';
import 'package:quadrapp_mobile/core/l10n/app_localizations.dart';

void main() {
  test('verifying the code with an account without app access says so and '
      'offers no retry', () {
    final es = lookupAppLocalizations(const Locale('es'));
    final en = lookupAppLocalizations(const Locale('en'));

    final textEs = verifyFailureText(es, const ForbiddenFailure());
    final textEn = verifyFailureText(en, const ForbiddenFailure());

    expect(
      textEs.message,
      'Esta cuenta no tiene acceso a la aplicación móvil.',
    );
    expect(
      textEn.message,
      "This account doesn't have access to the mobile app.",
    );
    expect(textEs.canRetry, isFalse);
    expect(textEs.message, isNot(contains('http')));
  });

  test('a wrong code still reads as a wrong code', () {
    final es = lookupAppLocalizations(const Locale('es'));

    final text = verifyFailureText(es, const UnauthorizedFailure());

    expect(text.message, es.iam_errorCodeInvalid);
  });
}
