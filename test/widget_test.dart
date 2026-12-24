import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature_addon/main.dart';

void main() {
  setUp(() {
    appLanguage.value = 'he';
    appThemeMode.value = ThemeMode.light;
  });

  testWidgets('Mobile (<600px) shows short title, 3-tab NavigationBar, and switches tabs', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.text(getStr('dashboard_short_title')), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // Switch to PDF Tools tab
    await tester.tap(find.text(getStr('nav_tools')));
    await tester.pump();
    expect(find.text(getStr('pdf_compressor_title')), findsWidgets);

    // Switch to Signatures tab
    await tester.tap(find.text(getStr('nav_signatures')));
    await tester.pump();
    expect(find.text(getStr('manage_signatures')), findsWidgets);
  });

  testWidgets('Tablet (>=600px) uses NavigationRail instead of NavigationBar', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Dark mode AppBar toggle works for free without opening Paywall', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(appThemeMode.value, ThemeMode.light);

    await tester.tap(find.byIcon(Icons.dark_mode_outlined));
    await tester.pump(const Duration(milliseconds: 300));

    expect(appThemeMode.value, ThemeMode.dark);
    expect(find.text(getStr('pro_feature_title')), findsNothing);
  });
}
