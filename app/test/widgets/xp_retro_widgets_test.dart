import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/core/theme/xp_luna_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('XP Luna + 8-bit retro widgets', () {
    testWidgets('XpProgressBar renders 0%, 50%, 100% across all variants with zero scheduled frames',
        (tester) async {
      for (final variant in XpProgressVariant.values) {
        for (final val in const [0.0, 0.5, 1.0]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: XpProgressBar(
                    value: val,
                    variant: variant,
                    width: 120,
                    semanticsLabel: 'Test bar ${variant.name}',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(XpProgressBar), findsOneWidget);
          expect(
            find.bySemanticsLabel('Test bar ${variant.name}'),
            findsOneWidget,
          );
          expect(tester.binding.hasScheduledFrame, isFalse);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('XpPixelFrame renders child inside stepped 8-bit border without overflow',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: XpPixelFrame(
                backgroundColor: XpLunaColors.infoYellow,
                borderColor: XpLunaColors.amberBtnBorder,
                innerHighlightColor: Colors.white,
                innerShadowColor: XpLunaColors.bevelShadow,
                child: Text('8BIT_PIXEL_BADGE'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('8BIT_PIXEL_BADGE'), findsOneWidget);
      expect(find.byType(XpPixelFrame), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('XpTaskbar renders start button, window tab, and tray at 360px and 1024px',
        (tester) async {
      int startTaps = 0;
      int muteTaps = 0;
      int tabTaps = 0;

      for (final width in const [360.0, 1024.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 720)),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: XpTaskbar(
                    activeWindowTitle: 'NOIR_CITY.3D · RETRO_NOIR · 9x9 · 4P',
                    statusLabel: 'CLOSED::CIRCUIT',
                    isMuted: false,
                    turnNumber: 7,
                    onStartTap: () => startTaps++,
                    onToggleMute: () => muteTaps++,
                    onWindowTabTap: () => tabTaps++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('start'), findsOneWidget);
        expect(find.text('CLOSED::CIRCUIT'), findsOneWidget);
        expect(find.textContaining('NOIR_CITY.3D'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.text('start'));
      await tester.tap(find.byIcon(Icons.volume_up_rounded));
      await tester.tap(find.textContaining('NOIR_CITY.3D'));
      await tester.pumpAndSettle();

      expect(startTaps, 1);
      expect(muteTaps, 1);
      expect(tabTaps, 1);
    });

    testWidgets('XpCaptionButton and XpWindowIcon render all variants and handle taps',
        (tester) async {
      int tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                const XpWindowIcon(size: 16),
                XpCaptionButton(
                  icon: XpCaptionIcon.minimize,
                  onTap: () => tapped++,
                ),
                XpCaptionButton(
                  icon: XpCaptionIcon.maximize,
                  onTap: () => tapped++,
                ),
                XpCaptionButton(
                  icon: XpCaptionIcon.close,
                  onTap: () => tapped++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(XpWindowIcon), findsOneWidget);
      expect(find.byType(XpCaptionButton), findsNWidgets(3));

      await tester.tap(find.bySemanticsLabel('Minimize'));
      await tester.tap(find.bySemanticsLabel('Maximize'));
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();

      expect(tapped, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'XpButton, XpTitleBar, XpDialogShell, XpCaptionButton, and XpProgressBar use squared geometry, flat XP colors, and XpTitle / XpSans fonts',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                XpDialogShell(
                  title: 'Font',
                  onClose: () {},
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        XpButton(
                          label: 'OK',
                          variant: XpButtonVariant.green,
                          onTap: () {},
                        ),
                        const SizedBox(height: 6),
                        const XpProgressBar(value: 0.6, width: 100),
                        const SizedBox(height: 6),
                        const XpCaptionButton(icon: XpCaptionIcon.close),
                        const SizedBox(height: 6),
                        const Text(
                          'Sample body',
                          style: TextStyle(fontFamily: XpLunaColors.xpFontFamily),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify zero LinearGradient and zero rounded corners on XP containers.
      final containers = tester.widgetList<Container>(find.byType(Container));
      for (final container in containers) {
        final dec = container.decoration;
        if (dec is BoxDecoration) {
          expect(dec.gradient, isNull,
              reason: 'XP chrome must use flat colors without gradients');
          expect(dec.shape, BoxShape.rectangle);
          if (dec.borderRadius != null) {
            expect(dec.borderRadius, BorderRadius.zero);
          }
        }
      }

      // Verify XpButton and XpTitleBar text use XpLunaColors.xpTitleFontFamily,
      // and dialog body text uses XpLunaColors.xpFontFamily.
      final okText = tester.widget<Text>(find.text('OK'));
      expect(okText.style?.fontFamily, XpLunaColors.xpTitleFontFamily);
      final titleText = tester.widget<Text>(find.text('Font'));
      expect(titleText.style?.fontFamily, XpLunaColors.xpTitleFontFamily);
      final bodyText = tester.widget<Text>(find.text('Sample body'));
      expect(bodyText.style?.fontFamily, XpLunaColors.xpFontFamily);
      expect(tester.takeException(), isNull);
    });
  });
}
