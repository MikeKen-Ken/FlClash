import 'package:fl_clash/common/proxy_region.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'resolves Chinese keywords in order without English false positives',
    () {
    expect(resolveProxyFlagFromChineseKeywords('印度尼西亚 01'), '🇮🇩');
    expect(resolveProxyFlagFromChineseKeywords('印度 孟买 02'), '🇮🇳');
    expect(resolveProxyFlagFromChineseKeywords('Origin Server 01'), isNull);
    expect(resolveProxyFlagFromChineseKeywords('新加坡 狮城 03'), '🇸🇬');
    expect(resolveProxyFlagFromChineseKeywords('美国 硅谷 04'), '🇺🇸');
  });

  test('prefers leading flag emoji before Chinese keywords', () {
    expect(resolveProxyRegionFlag('🇯🇵 机场A 01'), '🇯🇵');
    expect(resolveProxyRegionFlag('  🇭🇰 BGP 02'), '🇭🇰');
    expect(resolveProxyRegionFlag('台北高速专线'), '🇹🇼');
    expect(resolveProxyRegionFlag('DIRECT'), isNull);
  });

  test('extracts unique group region flags sorted A-Z by English label', () {
    const proxies = [
      Proxy(name: '🇺🇸 美国 01', type: 'ss'),
      Proxy(name: '🇯🇵 日本 01', type: 'ss'),
      Proxy(name: '🇭🇰 香港 01', type: 'ss'),
      Proxy(name: '香港备用', type: 'ss'),
      Proxy(name: '澳大利亚节点', type: 'ss'),
      Proxy(name: 'UnknownNode', type: 'ss'),
    ];

    final flags = extractGroupRegionFlags(proxies);
    expect(flags, ['🇦🇺', '🇭🇰', '🇯🇵', '🇺🇸']);
    expect(flags.map(regionLabelForFlag).toList(), [
      'Australia',
      'Hong Kong',
      'Japan',
      'United States',
    ]);
  });

  test('filters proxies by selected region flag', () {
    const proxies = [
      Proxy(name: '🇭🇰 香港 01', type: 'ss'),
      Proxy(name: '🇯🇵 日本 01', type: 'ss'),
      Proxy(name: '香港备用', type: 'ss'),
    ];

    expect(filterProxiesByRegion(proxies, null), hasLength(3));
    expect(
      filterProxiesByRegion(proxies, '🇭🇰').map((p) => p.name).toList(),
      ['🇭🇰 香港 01', '香港备用'],
    );
  });
}
