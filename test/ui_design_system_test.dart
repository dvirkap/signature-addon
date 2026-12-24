import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/app_theme.dart';
import 'package:signature_addon/main.dart';
import 'package:signature_addon/premium_paywall.dart';
import 'package:signature_addon/ui_components.dart';

void main() {
  group('AppTheme & AppColors', () {
    test('light and dark themes use Assistant font and distinct Executive Ink & Paper tokens', () {
      expect(AppTheme.lightTheme.textTheme.bodyLarge?.fontFamily, 'Assistant');
      expect(AppTheme.darkTheme.textTheme.bodyLarge?.fontFamily, 'Assistant');
      expect(AppTheme.lightTheme.extension<AppColors>()?.brandPrimary, const Color(0xFF1B3B6F));
      expect(AppTheme.darkTheme.extension<AppColors>()?.brandPrimary, const Color(0xFF60A5FA));
      expect(AppTheme.lightTheme.scaffoldBackgroundColor, const Color(0xFFF7F8FA));
      expect(AppTheme.darkTheme.scaffoldBackgroundColor, const Color(0xFF0B1120));
    });
  });

  group('isRtl', () {
    test('returns true for RTL languages and false for LTR languages', () {
      expect(isRtl('he'), isTrue);
      expect(isRtl('ar'), isTrue);
      expect(isRtl('fa'), isTrue);
      expect(isRtl('ur'), isTrue);
      expect(isRtl('en'), isFalse);
      expect(isRtl('fr'), isFalse);
    });
  });

  group('friendlyErrorMessage', () {
    test('returns fallback message without leaking raw exception details', () {
      final msg = friendlyErrorMessage(
        Exception('SECRET_INTERNAL_STACKTRACE_12345'),
        fallbackMessage: 'אירעה שגיאה. נסה שוב.',
      );
      expect(msg, 'אירעה שגיאה. נסה שוב.');
      expect(msg.contains('SECRET_INTERNAL_STACKTRACE_12345'), isFalse);
    });
  });

  group('Shared UI Components', () {
    testWidgets('ProBadge displays for Free users and hides for Pro users', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Column(
              children: [
                ProBadge(isPro: false),
                ProBadge(isPro: true),
              ],
            ),
          ),
        ),
      );
      expect(find.text('PRO'), findsOneWidget);
    });

    testWidgets('AppEmptyState renders copy and fires primary CTA', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AppEmptyState(
              icon: Icons.description_outlined,
              title: 'אין מסמכים',
              subtitle: 'המסמכים שלך יופיעו כאן.',
              primaryActionLabel: 'בחר קובץ',
              onPrimaryAction: () => tapped = true,
            ),
          ),
        ),
      );
      expect(find.text('אין מסמכים'), findsOneWidget);
      await tester.tap(find.text('בחר קובץ'));
      expect(tapped, isTrue);
    });

    testWidgets('AppDocumentCard handles 47-char filename without overflow', (tester) async {
      const longName = 'contract_agreement_2026_final_signed_version_ok.pdf';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SizedBox(
              width: 320,
              child: AppDocumentCard(
                leading: Icon(Icons.picture_as_pdf),
                title: longName,
                subtitle: '24/12/2026 • 1.2 MB',
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(longName), findsOneWidget);
    });

    testWidgets('AppBottomSheetShell renders handle, title, and footer', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: AppBottomSheetShell(
              textDirection: TextDirection.rtl,
              title: 'כותרת לדוגמה',
              footer: Text('כפתור תחתון'),
              child: Text('תוכן'),
            ),
          ),
        ),
      );
      expect(find.text('כותרת לדוגמה'), findsOneWidget);
      expect(find.text('תוכן'), findsOneWidget);
      expect(find.text('כפתור תחתון'), findsOneWidget);
    });

    testWidgets('PremiumPaywall renders without overflow at 360x640 with 1.5x text scale', (tester) async {
      appLanguage.value = 'he';
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: PremiumPaywall(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text(getStr('trust_one_time_privacy')), findsOneWidget);
    });
  });

  group('Drawing axis-lock cancellation', () {
    test('shouldCancelAxisLockTimer ignores minor jitter and cancels once scribbling', () {
      const start = Offset(100, 200);
      expect(shouldCancelAxisLockTimer(start, const Offset(100, 200)), isFalse);
      expect(shouldCancelAxisLockTimer(start, const Offset(106, 208)), isFalse); // distance 10 <= 12
      expect(shouldCancelAxisLockTimer(start, const Offset(112, 200)), isFalse); // distance 12 <= 12
      expect(shouldCancelAxisLockTimer(start, const Offset(113, 200)), isTrue);  // distance 13 > 12
      expect(shouldCancelAxisLockTimer(start, const Offset(140, 230)), isTrue);
    });
  });
}
