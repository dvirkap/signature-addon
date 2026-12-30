import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:signature_addon/app_theme.dart';
import 'package:signature_addon/main.dart';

class _FakePathProviderPlatform extends PathProviderPlatform {
  final String docPath;
  _FakePathProviderPlatform(this.docPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    appLanguage.value = 'he';
    appThemeMode.value = ThemeMode.light;
    tempDocDir = await Directory.systemTemp.createTemp('freesign_sig_test_');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempDocDir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.freesignpdf.app/intent'),
      (MethodCall call) async => null,
    );
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.freesignpdf.app/intent'),
      null,
    );
    if (await tempDocDir.exists()) {
      await tempDocDir.delete(recursive: true);
    }
  });

  group('Signature empty state & orientation preservation', () {
    testWidgets('empty signatures screen shows Draw, Camera, and Gallery from the start', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SignatureManagerScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text(getStr('draw_signature_cta')), findsOneWidget);
      expect(find.text(getStr('camera')), findsOneWidget);
      expect(find.text(getStr('gallery')), findsOneWidget);

      // Also verify no overflow in landscape
      tester.view.physicalSize = const Size(800, 360);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text(getStr('gallery')), findsOneWidget);
    });

    testWidgets('DashboardScreen preserves IndexedStack element across Portrait <-> Landscape', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MyApp());
      await tester.pump();
      await tester.tap(find.text(getStr('nav_signatures')));
      await tester.pump();

      final sigBodyFinder = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_SignatureManagerBody',
      );
      final Element indexedBefore = tester.element(find.byType(IndexedStack));
      final Element sigBodyBefore = tester.element(sigBodyFinder);

      // Cross the 600dp tablet breakpoint to Landscape (NavigationRail)
      tester.view.physicalSize = const Size(850, 390);
      await tester.pump();
      expect(find.byType(NavigationRail), findsOneWidget);

      expect(identical(indexedBefore, tester.element(find.byType(IndexedStack))), isTrue);
      expect(identical(sigBodyBefore, tester.element(sigBodyFinder)), isTrue);

      // Rotate back to Portrait (NavigationBar)
      tester.view.physicalSize = const Size(400, 800);
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);

      expect(identical(indexedBefore, tester.element(find.byType(IndexedStack))), isTrue);
      expect(identical(sigBodyBefore, tester.element(sigBodyFinder)), isTrue);
    });
  });

  group('SignatureLabelDialog landscape layout', () {
    testWidgets('keeps full TextField height and zero overflow in landscape with keyboard open', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(800, 360),
              viewInsets: EdgeInsets.only(bottom: 190),
            ),
            child: Scaffold(
              body: SignatureLabelDialog(
                locale: 'he',
                title: getStr('stamp_label_prompt_title'),
                hint: getStr('stamp_label_prompt_hint'),
                cancelLabel: getStr('cancel'),
                saveLabel: getStr('save'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'חתימה אישית');
      await tester.pump();

      expect(tester.takeException(), isNull);
      final Size fieldSize = tester.getSize(find.byType(TextField));
      expect(fieldSize.height, greaterThanOrEqualTo(44.0));
      expect(find.text('חתימה אישית'), findsOneWidget);
    });
  });

  group('getSignatureLabel', () {
    test('preserves dots and underscores inside encoded signature label', () {
      final file = File('/tmp/sig_1234567890_dr.%20a_b.png');
      expect(getSignatureLabel(file, 'en'), 'dr. a_b');
    });

    test('falls back to localized default when no label is present', () {
      final file = File('/tmp/sig_1234567890.png');
      expect(getSignatureLabel(file, 'he'), 'חתימה/חותמת');
      expect(getSignatureLabel(file, 'en'), 'Signature/Stamp');
    });
  });
}
