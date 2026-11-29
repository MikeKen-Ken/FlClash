import 'package:fl_clash/models/models.dart';

const customProxyOrderPrefKey = 'diy.profiles.customProxyOrder';
const defaultCustomProxyOrder = ['🇭🇰', '🇯🇵', '🇸🇬', '🇹🇼', '🇺🇸'];

List<String> normalizeCustomRegionOrder(Iterable<String> raw) {
  final unique = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    final flag = item.trim();
    if (flag.isNotEmpty && seen.add(flag)) {
      unique.add(flag);
    }
  }
  return unique.isEmpty ? List<String>.from(defaultCustomProxyOrder) : unique;
}

List<String> get knownRegionFlags => sortRegionFlagsAlphabetically([
  for (final rule in countryFlagKeywords) rule.flag,
]);

typedef CountryFlagRule = ({String flag, List<String> keywords});

// Order-sensitive Chinese country/region keyword table: more specific strings
// come before shorter prefixes to avoid English abbreviation false positives.
const List<CountryFlagRule> countryFlagKeywords = [
  (flag: '🇭🇰', keywords: ['香港']),
  (flag: '🇲🇴', keywords: ['澳门']),
  (flag: '🇹🇼', keywords: ['台湾', '台北', '高雄', '台中', '台南']),
  (
    flag: '🇨🇳',
    keywords: ['中国', '大陆', '回国', '上海', '北京', '广州', '深圳', '成都', '杭州'],
  ),
  (flag: '🇯🇵', keywords: ['日本', '东京', '大阪', '名古屋', '京都', '福冈', '札幌', '横滨']),
  (flag: '🇰🇷', keywords: ['韩国', '南韩', '首尔', '釜山']),
  (flag: '🇲🇳', keywords: ['蒙古']),
  (flag: '🇸🇬', keywords: ['新加坡', '狮城']),
  (flag: '🇮🇩', keywords: ['印度尼西亚', '印尼', '雅加达', '巴厘岛']),
  (flag: '🇲🇾', keywords: ['马来西亚', '吉隆坡']),
  (flag: '🇹🇭', keywords: ['泰国', '曼谷']),
  (flag: '🇻🇳', keywords: ['越南', '胡志明', '河内']),
  (flag: '🇵🇭', keywords: ['菲律宾', '马尼拉']),
  (flag: '🇰🇭', keywords: ['柬埔寨', '金边']),
  (flag: '🇱🇦', keywords: ['老挝']),
  (flag: '🇲🇲', keywords: ['缅甸']),
  (flag: '🇮🇳', keywords: ['印度', '孟买', '新德里', '班加罗尔']),
  (flag: '🇵🇰', keywords: ['巴基斯坦']),
  (flag: '🇧🇩', keywords: ['孟加拉']),
  (flag: '🇱🇰', keywords: ['斯里兰卡']),
  (flag: '🇰🇿', keywords: ['哈萨克斯坦', '哈萨克']),
  (flag: '🇦🇪', keywords: ['阿联酋', '迪拜', '阿布扎比']),
  (flag: '🇸🇦', keywords: ['沙特']),
  (flag: '🇶🇦', keywords: ['卡塔尔']),
  (flag: '🇮🇱', keywords: ['以色列']),
  (flag: '🇮🇷', keywords: ['伊朗']),
  (flag: '🇹🇷', keywords: ['土耳其', '伊斯坦布尔']),
  (flag: '🇧🇾', keywords: ['白俄罗斯']),
  (flag: '🇷🇺', keywords: ['俄罗斯', '莫斯科', '圣彼得堡']),
  (flag: '🇺🇦', keywords: ['乌克兰']),
  (flag: '🇷🇴', keywords: ['罗马尼亚']),
  (flag: '🇩🇪', keywords: ['德国', '法兰克福', '柏林', '慕尼黑', '汉堡']),
  (flag: '🇫🇷', keywords: ['法国', '巴黎', '马赛']),
  (flag: '🇬🇧', keywords: ['英国', '伦敦', '曼彻斯特']),
  (flag: '🇮🇪', keywords: ['爱尔兰', '都柏林']),
  (flag: '🇳🇱', keywords: ['荷兰', '阿姆斯特丹']),
  (flag: '🇧🇪', keywords: ['比利时', '布鲁塞尔']),
  (flag: '🇱🇺', keywords: ['卢森堡']),
  (flag: '🇨🇭', keywords: ['瑞士', '苏黎世', '日内瓦']),
  (flag: '🇦🇹', keywords: ['奥地利', '维也纳']),
  (flag: '🇮🇹', keywords: ['意大利', '罗马', '米兰']),
  (flag: '🇪🇸', keywords: ['西班牙', '马德里', '巴塞罗那']),
  (flag: '🇵🇹', keywords: ['葡萄牙', '里斯本']),
  (flag: '🇬🇷', keywords: ['希腊', '雅典']),
  (flag: '🇸🇪', keywords: ['瑞典', '斯德哥尔摩']),
  (flag: '🇳🇴', keywords: ['挪威', '奥斯陆']),
  (flag: '🇫🇮', keywords: ['芬兰', '赫尔辛基']),
  (flag: '🇩🇰', keywords: ['丹麦', '哥本哈根']),
  (flag: '🇮🇸', keywords: ['冰岛']),
  (flag: '🇵🇱', keywords: ['波兰', '华沙']),
  (flag: '🇨🇿', keywords: ['捷克']),
  (flag: '🇸🇰', keywords: ['斯洛伐克']),
  (flag: '🇸🇮', keywords: ['斯洛文尼亚']),
  (flag: '🇭🇺', keywords: ['匈牙利', '布达佩斯']),
  (flag: '🇧🇬', keywords: ['保加利亚']),
  (flag: '🇷🇸', keywords: ['塞尔维亚']),
  (flag: '🇭🇷', keywords: ['克罗地亚']),
  (
    flag: '🇺🇸',
    keywords: [
      '美国',
      '纽约',
      '洛杉矶',
      '圣何塞',
      '阿什本',
      '华盛顿',
      '波士顿',
      '迈阿密',
      '西雅图',
      '芝加哥',
      '达拉斯',
      '休斯顿',
      '丹佛',
      '凤凰城',
      '圣地亚哥',
      '夏威夷',
      '硅谷',
    ],
  ),
  (flag: '🇨🇦', keywords: ['加拿大', '多伦多', '温哥华', '蒙特利尔']),
  (flag: '🇲🇽', keywords: ['墨西哥']),
  (flag: '🇧🇷', keywords: ['巴西', '圣保罗', '里约']),
  (flag: '🇦🇷', keywords: ['阿根廷']),
  (flag: '🇨🇱', keywords: ['智利']),
  (flag: '🇨🇴', keywords: ['哥伦比亚']),
  (flag: '🇵🇪', keywords: ['秘鲁']),
  (flag: '🇿🇦', keywords: ['南非', '约翰内斯堡']),
  (flag: '🇪🇬', keywords: ['埃及', '开罗']),
  (flag: '🇳🇬', keywords: ['尼日利亚']),
  (flag: '🇰🇪', keywords: ['肯尼亚']),
  (flag: '🇲🇦', keywords: ['摩洛哥']),
  (flag: '🇦🇺', keywords: ['澳大利亚', '澳洲', '悉尼', '墨尔本', '布里斯班', '珀斯']),
  (flag: '🇳🇿', keywords: ['新西兰', '奥克兰']),
];

const Map<String, String> regionFlagLabels = {
  '🇭🇰': 'Hong Kong',
  '🇲🇴': 'Macao',
  '🇹🇼': 'Taiwan',
  '🇨🇳': 'China',
  '🇯🇵': 'Japan',
  '🇰🇷': 'South Korea',
  '🇲🇳': 'Mongolia',
  '🇸🇬': 'Singapore',
  '🇮🇩': 'Indonesia',
  '🇲🇾': 'Malaysia',
  '🇹🇭': 'Thailand',
  '🇻🇳': 'Vietnam',
  '🇵🇭': 'Philippines',
  '🇰🇭': 'Cambodia',
  '🇱🇦': 'Laos',
  '🇲🇲': 'Myanmar',
  '🇮🇳': 'India',
  '🇵🇰': 'Pakistan',
  '🇧🇩': 'Bangladesh',
  '🇱🇰': 'Sri Lanka',
  '🇰🇿': 'Kazakhstan',
  '🇦🇪': 'United Arab Emirates',
  '🇸🇦': 'Saudi Arabia',
  '🇶🇦': 'Qatar',
  '🇮🇱': 'Israel',
  '🇮🇷': 'Iran',
  '🇹🇷': 'Turkey',
  '🇧🇾': 'Belarus',
  '🇷🇺': 'Russia',
  '🇺🇦': 'Ukraine',
  '🇷🇴': 'Romania',
  '🇩🇪': 'Germany',
  '🇫🇷': 'France',
  '🇬🇧': 'United Kingdom',
  '🇮🇪': 'Ireland',
  '🇳🇱': 'Netherlands',
  '🇧🇪': 'Belgium',
  '🇱🇺': 'Luxembourg',
  '🇨🇭': 'Switzerland',
  '🇦🇹': 'Austria',
  '🇮🇹': 'Italy',
  '🇪🇸': 'Spain',
  '🇵🇹': 'Portugal',
  '🇬🇷': 'Greece',
  '🇸🇪': 'Sweden',
  '🇳🇴': 'Norway',
  '🇫🇮': 'Finland',
  '🇩🇰': 'Denmark',
  '🇮🇸': 'Iceland',
  '🇵🇱': 'Poland',
  '🇨🇿': 'Czechia',
  '🇸🇰': 'Slovakia',
  '🇸🇮': 'Slovenia',
  '🇭🇺': 'Hungary',
  '🇧🇬': 'Bulgaria',
  '🇷🇸': 'Serbia',
  '🇭🇷': 'Croatia',
  '🇺🇸': 'United States',
  '🇨🇦': 'Canada',
  '🇲🇽': 'Mexico',
  '🇧🇷': 'Brazil',
  '🇦🇷': 'Argentina',
  '🇨🇱': 'Chile',
  '🇨🇴': 'Colombia',
  '🇵🇪': 'Peru',
  '🇿🇦': 'South Africa',
  '🇪🇬': 'Egypt',
  '🇳🇬': 'Nigeria',
  '🇰🇪': 'Kenya',
  '🇲🇦': 'Morocco',
  '🇦🇺': 'Australia',
  '🇳🇿': 'New Zealand',
};

/// Resolves a region flag strictly from Chinese keywords in [proxyName].
String? resolveProxyFlagFromChineseKeywords(String proxyName) {
  for (final rule in countryFlagKeywords) {
    for (final keyword in rule.keywords) {
      if (proxyName.contains(keyword)) {
        return rule.flag;
      }
    }
  }
  return null;
}

/// Resolves a proxy's region flag: prefers a leading known emoji flag, then
/// falls back to [resolveProxyFlagFromChineseKeywords]. Returns null if
/// unknown.
String? resolveProxyRegionFlag(String proxyName) {
  final trimmed = proxyName.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  for (final rule in countryFlagKeywords) {
    if (trimmed.startsWith(rule.flag)) {
      return rule.flag;
    }
  }
  return resolveProxyFlagFromChineseKeywords(trimmed);
}

String regionLabelForFlag(String flag) {
  return regionFlagLabels[flag] ?? flag;
}

List<String> sortRegionFlagsAlphabetically(Iterable<String> flags) {
  final unique = flags.toSet().toList();
  unique.sort((a, b) {
    final labelA = regionLabelForFlag(a).toLowerCase();
    final labelB = regionLabelForFlag(b).toLowerCase();
    final cmp = labelA.compareTo(labelB);
    if (cmp != 0) {
      return cmp;
    }
    return a.compareTo(b);
  });
  return unique;
}

List<String> extractGroupRegionFlags(List<Proxy> proxies) {
  final flags = <String>{};
  for (final proxy in proxies) {
    final flag = resolveProxyRegionFlag(proxy.name);
    if (flag != null) {
      flags.add(flag);
    }
  }
  return sortRegionFlagsAlphabetically(flags);
}

List<Proxy> filterProxiesByRegion(List<Proxy> proxies, String? regionFlag) {
  if (regionFlag == null || regionFlag.isEmpty) {
    return proxies;
  }
  return proxies
      .where((proxy) => resolveProxyRegionFlag(proxy.name) == regionFlag)
      .toList();
}
