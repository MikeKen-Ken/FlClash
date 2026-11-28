import 'package:fl_clash/views/proxies/region_bar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('hides ProxyRegionBar when fewer than two regions exist', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        homeBuilder: (child) => HostScaffold(body: child),
        child: ProxyRegionBar(
          flags: const ['🇭🇰'],
          selectedFlag: null,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('All'), findsNothing);
  });

  testWidgets('renders regions in order and toggles selection on tap', (
    tester,
  ) async {
    String? picked = 'initial';
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('en'),
        homeBuilder: (child) => HostScaffold(body: child),
        child: ProxyRegionBar(
          flags: const ['🇭🇰', '🇯🇵', '🇺🇸'],
          selectedFlag: '🇯🇵',
          onSelected: (flag) => picked = flag,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('All'), findsOneWidget);
    expect(find.text('🇭🇰 Hong Kong'), findsOneWidget);
    expect(find.text('🇯🇵 Japan'), findsOneWidget);
    expect(find.text('🇺🇸 United States'), findsOneWidget);

    await tester.tap(find.text('🇭🇰 Hong Kong'));
    await tester.pump();
    expect(picked, '🇭🇰');

    await tester.tap(find.text('🇯🇵 Japan'));
    await tester.pump();
    expect(picked, isNull);
  });
}
