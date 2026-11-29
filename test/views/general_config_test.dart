import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1000, 3000);
  });

  tearDown(() => container.dispose());

  Future<void> pumpGeneralView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: GeneralView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('keeps the update settings off the requests group', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;

    expect(find.widgetWithText(ListHeader, l.requests), findsOneWidget);
    expect(find.text(l.userAgent), findsOneWidget);
    expect(find.text(l.checkCertificate), findsOneWidget);
    expect(find.text(l.checkCertificateDesc), findsOneWidget);
    expect(find.text(l.autoCheckUpdate), findsNothing);
    expect(find.text(l.updateChannel), findsNothing);
  });

  testWidgets('omits core override editors while keeping runtime controls', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;

    expect(find.text(l.addOverrideEntry), findsNothing);
    expect(find.text('Hosts'), findsNothing);
    expect(find.text(l.alwaysFindProcess), findsNothing);
    expect(find.text('Randomize safe port'), findsOneWidget);
    expect(find.text(l.logcat), findsOneWidget);
  });
}
