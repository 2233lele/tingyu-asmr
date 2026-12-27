// 樱册 SakuraLog core: data model, settings normalization, merge, search,
// translation helpers. Ported from web version logic so
// phone / web / Flutter share one sync shape.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const List<String> kStatuses = ['想听', '在听', '已听完', '搁置', '弃坑'];
const List<List<String>> kSources = [
  ['dlsite', 'DLsite'],
];

typedef Json = Map<String, dynamic>;

Json asJson(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry(k.toString(), val)) : <String, dynamic>{};
List<dynamic> asList(dynamic v) => v is List ? v : const [];
List<String> asStrList(dynamic v) =>
    asList(v).map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList();
String asStr(dynamic v) => v == null ? '' : v.toString();
int asInt(dynamic v) => v is num ? v.toInt() : int.tryParse(asStr(v)) ?? 0;
double asDouble(dynamic v) => v is num ? v.toDouble() : double.tryParse(asStr(v)) ?? 0;
bool asBool(dynamic v) => v == true || v == 1 || v == 'true';

String sourceName(String key) {
  for (final s in kSources) {
    if (s[0] == key) return s[1];
  }
  return key;
}

String? sourceKey(String name) {
  final n = name.toLowerCase();
  for (final s in kSources) {
    if (s[0] == n || s[1].toLowerCase() == n) return s[0];
  }
  return null;
}

/// Normalize settings from either shape:
/// web {theme:"light/dark/auto", sort:"recent/rating", sources:{key:bool}}
/// native {theme:0/1/2, sort:0/1, sourceOrder:[names], sourceOff:[names]}
/// Result keeps both shapes in sync.
Json normalizeSettings(dynamic raw) {
  final s = <String, dynamic>{
    'nsfw': false,
    'nsfwAckAt': 0,
    'theme': 'light',
    'cols': 3,
    'sort': 'recent',
    'autoSync': true,
    ...asJson(raw),
  };
  final theme = s['theme'];
  if (theme is num) {
    s['theme'] = ['auto', 'light', 'dark'][theme.toInt().clamp(0, 2)];
  }
  if (!['light', 'dark', 'auto'].contains(s['theme'])) s['theme'] = 'light';
  final sort = s['sort'];
  if (sort is num) s['sort'] = sort == 1 ? 'rating' : 'recent';
  if (!['recent', 'rating'].contains(s['sort'])) s['sort'] = 'recent';
  s['cols'] = asInt(s['cols']).clamp(2, 4);
  s['nsfw'] = asBool(s['nsfw']);
  s['autoSync'] = s['autoSync'] == null ? true : asBool(s['autoSync']);

  Json sources;
  if (s['sources'] is Map) {
    sources = asJson(s['sources']);
    for (final src in kSources) {
      sources.putIfAbsent(src[0], () => true);
    }
  } else {
    final off = asStrList(s['sourceOff']).map(sourceKey).whereType<String>().toSet();
    sources = {for (final src in kSources) src[0]: !off.contains(src[0])};
  }
  for (final src in kSources) {
    sources[src[0]] = asBool(sources[src[0]]);
  }
  s['sources'] = sources;

  final order = <String>[];
  for (final n in asStrList(s['sourceOrder'])) {
    final k = sourceKey(n);
    if (k != null && !order.contains(k)) order.add(k);
  }
  for (final src in kSources) {
    if (!order.contains(src[0])) order.add(src[0]);
  }
  s['sourceOrder'] = order.map(sourceName).toList();
  s['sourceOff'] = [
    for (final src in kSources)
      if (sources[src[0]] != true) src[1]
  ];
  return s;
}

/// Serialize for sync/export in the native-compatible shape (numeric
/// theme/sort + sourceOrder/sourceOff), keeping web fields too.
Json serializeData(Json data, String langPref) {
  final s = normalizeSettings(data['settings']);
  final settings = <String, dynamic>{
    ...s,
    'theme': {'auto': 0, 'light': 1, 'dark': 2}[s['theme']] ?? 1,
    'sort': s['sort'] == 'rating' ? 1 : 0,
    'lang': langPref,
  };
  return {...data, 'settings': settings};
}

/// Canonical form for sync change detection: serialized shape, top-level
/// updatedAt dropped, records sorted by id, categories sorted, map keys
/// sorted recursively. Two packs with the same content canonicalize equal
/// regardless of key/record order or who wrote them last.
dynamic _canonValue(dynamic v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _canonValue(v[k])};
  }
  if (v is List) return v.map(_canonValue).toList();
  return v;
}

String canonicalSyncJson(Json data, String langPref) {
  final pack = serializeData(data, langPref);
  final records = recordsOf(pack).map((r) {
    // mergeData fills these with empty maps; a pack written by the web
    // version may not have them. Empty means absent — don't let that
    // alone trigger a write.
    final c = {...r};
    for (final k in ['externalIds', 'sourceIds', 'tagIds']) {
      if (c[k] is Map && (c[k] as Map).isEmpty) c.remove(k);
    }
    return c;
  }).toList()
    ..sort((a, b) => asStr(a['id']).compareTo(asStr(b['id'])));
  final cats = asStrList(pack['categories'])..sort();
  return jsonEncode(_canonValue({
    'records': records,
    'categories': cats,
    'settings': pack['settings'],
    'tombstones': asJson(pack['tombstones']),
  }));
}

/// FNV-1a (two 32-bit lanes) over the canonical JSON. Only used to decide
/// whether a sync PUT is needed at all, so a fast non-crypto hash is fine.
String syncContentHash(Json data, String langPref) {
  final bytes = utf8.encode(canonicalSyncJson(data, langPref));
  var h1 = 0x811c9dc5, h2 = 0x01000193 ^ 0x811c9dc5;
  for (final b in bytes) {
    h1 = ((h1 ^ b) * 0x01000193) & 0xffffffff;
    h2 = ((h2 ^ (b + 0x9e)) * 0x85ebca6b) & 0xffffffff;
  }
  return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
}

Json emptyData() => {
      'records': <dynamic>[],
      'categories': <dynamic>[],
      'settings': normalizeSettings(null),
      'tombstones': <String, dynamic>{},
      'updatedAt': 0,
    };

List<Json> recordsOf(Json data) => asList(data['records']).map(asJson).toList();

List<Map<String, String>> tagsMetaOf(Json r) {
  final out = <Map<String, String>>[];
  final seen = <String>{};
  for (final e in asList(r['tagsMeta'])) {
    final m = asJson(e);
    final name = asStr(m['name']);
    if (name.isEmpty || seen.contains(name)) continue;
    seen.add(name);
    out.add({'id': asStr(m['id']), 'name': name, 'category': asStr(m['category'])});
  }
  final tagIds = asJson(r['tagIds']);
  for (final e in tagIds.entries) {
    if (seen.contains(e.key)) continue;
    seen.add(e.key);
    out.add({'id': asStr(e.value), 'name': e.key, 'category': ''});
  }
  return out;
}

List<Map<String, String>> mergeTagsMeta(dynamic a, dynamic b) {
  final out = <Map<String, String>>[];
  final byName = <String, Map<String, String>>{};
  for (final list in [a, b]) {
    for (final e in asList(list)) {
      final m = asJson(e);
      final name = asStr(m['name']);
      if (name.isEmpty) continue;
      final prev = byName[name];
      if (prev == null) {
        final item = {'id': asStr(m['id']), 'name': name, 'category': asStr(m['category'])};
        byName[name] = item;
        out.add(item);
      } else {
        if (prev['id']!.isEmpty) prev['id'] = asStr(m['id']);
        if (prev['category']!.isEmpty) prev['category'] = asStr(m['category']);
      }
    }
  }
  return out;
}

/// Keep tags / tagsMeta / tagIds mutually consistent on a record.
void syncTagFields(Json r) {
  final meta = tagsMetaOf(r);
  final tags = asStrList(r['tags']);
  for (final m in meta) {
    if (!tags.contains(m['name'])) tags.add(m['name']!);
  }
  r['tags'] = tags;
  r['tagsMeta'] = meta;
  r['tagIds'] = {
    for (final m in meta)
      if (m['id']!.isNotEmpty) m['name']!: m['id']!
  };
}

/// Merge two data packs: records by id (newer updatedAt wins, tags union),
/// tombstones delete, categories union, settings from newer pack.
Json mergeData(Json a, Json b) {
  final byId = <String, Json>{};
  for (final r in [...recordsOf(a), ...recordsOf(b)]) {
    sanitizeTitleZh(r);
    final id = asStr(r['id']);
    if (id.isEmpty) continue;
    final prev = byId[id];
    if (prev == null) {
      byId[id] = r;
      continue;
    }
    final winner = asInt(r['updatedAt']) > asInt(prev['updatedAt']) ? r : prev;
    final loser = identical(winner, r) ? prev : r;
    if (titleZhRankOf(loser) < titleZhRankOf(winner)) {
      winner['titleZh'] = loser['titleZh'];
      winner['titleZhRank'] = titleZhRankOf(loser);
    }
    final tags = <String>[...asStrList(winner['tags'])];
    for (final t in asStrList(loser['tags'])) {
      if (!tags.contains(t)) tags.add(t);
    }
    winner['tags'] = tags;
    winner['tagsMeta'] = mergeTagsMeta(winner['tagsMeta'], loser['tagsMeta']);
    // union source ids from both shapes
    final ids = <String, dynamic>{...asJson(loser['externalIds']), ...asJson(winner['externalIds'])};
    winner['externalIds'] = ids;
    winner['sourceIds'] = {
      ...asJson(loser['sourceIds']),
      ...asJson(winner['sourceIds']),
      for (final e in ids.entries) sourceName(e.key): e.value,
    };
    syncTagFields(winner);
    byId[id] = winner;
  }
  final tomb = <String, dynamic>{...asJson(a['tombstones']), ...asJson(b['tombstones'])};
  tomb.forEach((id, ts) {
    final r = byId[id];
    if (r != null && asInt(r['updatedAt']) <= asInt(ts)) byId.remove(id);
  });
  final cats = <String>[];
  for (final c in [...asStrList(a['categories']), ...asStrList(b['categories'])]) {
    if (!cats.contains(c)) cats.add(c);
  }
  final newer = asInt(a['updatedAt']) > asInt(b['updatedAt']) ? a : b;
  return {
    'records': byId.values.toList(),
    'categories': cats,
    'settings': normalizeSettings(newer['settings'] ?? a['settings']),
    'tombstones': tomb,
    'updatedAt': asInt(a['updatedAt']) > asInt(b['updatedAt'])
        ? asInt(a['updatedAt'])
        : asInt(b['updatedAt']),
  };
}

// ---------- text helpers ----------

bool isBadTranslation(dynamic out) {
  if (out == null) return true;
  final t = out.toString().trim();
  if (t.isEmpty || RegExp(r'^null$', caseSensitive: false).hasMatch(t)) return true;
  if (RegExp(r'^undefined$', caseSensitive: false).hasMatch(t)) return true;
  return RegExp(
          r'MYMEMORY WARNING|YOU USED ALL AVAILABLE|QUERY LENGTH LIMIT|TRANSLATED\.NET|INVALID SOURCE LANGUAGE|INVALID TARGET LANGUAGE|INVALID EMAIL|NO QUERY SPECIFIED|PLEASE SELECT TWO DISTINCT LANGUAGES|IS AN INVALID|ERROR 403|ERROR 429|TOO MANY REQUESTS',
          caseSensitive: false)
      .hasMatch(t);
}

String cleanDescription(dynamic v) {
  var t = v == null ? '' : v.toString();
  if (RegExp(r'^\s*(null|undefined)\s*$', caseSensitive: false).hasMatch(t)) return '';
  t = t.replaceAll(
      RegExp(r'^\s*\[(来自|來源|from(?=[\s\]]))[^\n]*$', multiLine: true, caseSensitive: false), '');
  t = t.replaceAll(
      RegExp(r'^\s*(来自|來源|来源|from)\s*[:：].*(https?://|\[url)[^\n]*$',
          multiLine: true, caseSensitive: false),
      '');
  t = t.replaceAll(RegExp(r'\[img[^\]]*\][\s\S]*?\[/img\]', caseSensitive: false), '');
  t = t.replaceAllMapped(
      RegExp(r'\[url\s*=[^\]]*\]([\s\S]*?)\[/url\]', caseSensitive: false), (m) => m[1] ?? '');
  t = t.replaceAllMapped(
      RegExp(r'\[url\]([\s\S]*?)\[/url\]', caseSensitive: false), (m) => m[1] ?? '');
  t = t.replaceAll(RegExp(r'\[br\s*/?\]', caseSensitive: false), '\n');
  t = t.replaceAll(
      RegExp(r'\[/?(b|i|u|s|quote|spoiler|code|color|size|font|align|center|list|\*|table|tr|td)[^\]]*\]',
          caseSensitive: false),
      '');
  t = t.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  t = t.replaceAll(RegExp(r'</(p|div|li|tr|h[1-6])>', caseSensitive: false), '\n');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  t = t
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  t = t.replaceAll(RegExp(r'^\s*https?://\S+\s*$', multiLine: true), '');
  t = t.replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return t.trim();
}

String detectScript(String text) {
  var kana = 0, han = 0, hangul = 0, latin = 0;
  for (final n in text.runes) {
    if (n >= 0x3040 && n <= 0x30FF) {
      kana++;
    } else if (n >= 0x4E00 && n <= 0x9FFF) {
      han++;
    } else if (n >= 0xAC00 && n <= 0xD7AF) {
      hangul++;
    } else if ((n >= 65 && n <= 90) || (n >= 97 && n <= 122)) {
      latin++;
    }
  }
  if (kana > 0) return 'ja';
  if (hangul > han && hangul > latin) return 'ko';
  if (han > 0) return 'zh';
  if (latin > 0) return 'en';
  return '';
}

bool needsTranslation(String text, String tl) {
  if (text.trim().isEmpty) return false;
  final d = detectScript(text);
  if (d.isEmpty) return false;
  if (tl == 'ja') return d != 'ja';
  if (tl == 'en') return d != 'en';
  return d == 'ja' || d == 'ko' || d == 'en';
}

String normTitle(dynamic t) {
  var s = asStr(t).toLowerCase();
  // NFKC-ish: fullwidth ascii -> halfwidth
  s = String.fromCharCodes(s.runes.map((n) => (n >= 0xFF01 && n <= 0xFF5E) ? n - 0xFEE0 : n));
  return s.replaceAll(RegExp(r'[\s\-_:：·・~〜!！?？' "'" r'「」『』()（）*☆★♪]'), '');
}

String normMatch(dynamic t) {
  final s = normTitle(t);
  return String.fromCharCodes(
      s.runes.map((n) => (n >= 0x30A1 && n <= 0x30F6) ? n - 0x60 : n));
}

const List<List<String>> kQueryEquiv = [
  ['猫', 'ねこ', 'neko'],
  ['桜', '樱', 'さくら', 'sakura'],
  ['姫', 'ひめ', 'hime'],
  ['恋', 'こい', 'koi'],
];

List<String> queryVariants(String kw) {
  final q = normMatch(kw);
  final out = <String>{q};
  for (final group in kQueryEquiv) {
    for (final term in group) {
      if (q.contains(term)) {
        for (final alt in group) {
          out.add(q.replaceAll(term, alt));
        }
      }
    }
  }
  return out.where((e) => e.isNotEmpty).toList();
}

int titleScore(String kw, Json r) {
  final fields = [r['title'], r['titleZh'], r['altTitle']]
      .map(normMatch)
      .where((e) => e.isNotEmpty)
      .toList();
  final dev = normMatch(r['developer']);
  var best = 0;
  for (final v in queryVariants(kw)) {
    for (final f in fields) {
      if (f == v) {
        best = best > 100 ? best : 100;
      } else if (f.startsWith(v)) {
        best = best > 70 ? best : 70;
      } else if (f.contains(v)) {
        best = best > 50 ? best : 50;
      } else if (v.length >= 3) {
        var hit = 0;
        for (var i = 0; i < v.length - 1; i++) {
          if (f.contains(v.substring(i, i + 2))) hit++;
        }
        final sc = (hit / (v.length - 1) * 40).round();
        if (sc > best) best = sc;
      }
    }
    if (dev.isNotEmpty && dev.contains(v) && best < 35) best = 35;
  }
  return best;
}

final RegExp _galStrong = RegExp(
    r'galgame|视觉小说|視覚小説|visual\s*novel|(^|[^a-z])vn([^a-z]|$)|美少女|乙女|エロゲ|恋爱冒险|dating\s*sim',
    caseSensitive: false);
final RegExp _nonGal = RegExp(
    r'手游|网游|mmorpg|非对称|竞技|moba|(^|[^a-z])fps([^a-z]|$)|(^|[^a-z])puz([^a-z]|$)|益智|休闲|挂机|放置|roguelike|(^|[^a-z])dbg([^a-z]|$)|塔防|(^|[^a-z])slg([^a-z]|$)|模拟经营|赛车|体育|射击|卡牌|棋牌|格斗|平台跳跃',
    caseSensitive: false);

String classifyGal(String blob, String typeText) {
  if (_galStrong.hasMatch(blob)) return 'gal';
  if (_nonGal.hasMatch(blob)) return 'nongal';
  if (RegExp(r'(^|[^a-z])adv([^a-z]|$)', caseSensitive: false).hasMatch(blob)) return 'gal';
  if (RegExp(r'(^|[^a-z])avg([^a-z]|$)', caseSensitive: false).hasMatch(blob) &&
      RegExp(r'恋爱|恋愛').hasMatch(blob)) return 'gal';
  if (RegExp(r'^(sim|simulation|模拟|シミュレーション)$', caseSensitive: false)
      .hasMatch(typeText.trim())) return 'nongal';
  return 'unknown';
}

String workYear(Json w) {
  final y = asStr(w['releaseDate']);
  if (y.length < 4) return '';
  final head = y.substring(0, 4);
  return RegExp(r'^\d{4}$').hasMatch(head) && head != '0000' ? head : '';
}

// ---- 官方中文名 (official Chinese title) ----
// Priority: VNDB titles zh-Hans official > zh-Hant official > zh-Hans >
// zh-Hant; Bangumi name_cn, else a Han-only alias from infobox 别名/中文名.
// No Chinese title -> original. Titles are NEVER machine-translated.
String officialZhFromTitles(dynamic titles) {
  final list = asList(titles).map(asJson).toList();
  for (final officialOnly in [true, false]) {
    for (final lang in ['zh-Hans', 'zh-Hant']) {
      for (final t in list) {
        if (asStr(t['lang']) == lang &&
            (!officialOnly || asBool(t['official'])) &&
            asStr(t['title']).trim().isNotEmpty) {
          return asStr(t['title']).trim();
        }
      }
    }
  }
  return '';
}

/// Name priority rank: 1 官方简中, 2 官方繁中, 3 民间汉化名
/// (Bangumi 中文名/别名 or non-official VNDB zh title), 9 none.
/// MT (4) and original (5) are display fallbacks, never stored.
int officialZhRankFromTitles(dynamic titles) {
  final list = asList(titles).map(asJson).toList();
  bool has(String lang, bool official) => list.any((t) =>
      asStr(t['lang']) == lang &&
      asBool(t['official']) == official &&
      asStr(t['title']).trim().isNotEmpty);
  if (has('zh-Hans', true)) return 1;
  if (has('zh-Hant', true)) return 2;
  if (has('zh-Hans', false) || has('zh-Hant', false)) return 3;
  return 9;
}

const Map<String,String> kTagZh = {
  "ASMR": "ASMR",
  "バイノーラル/ダミヘ": "双耳/人头麦",
  "バイノーラル": "双耳",
  "ダミヘ": "人头麦",
  "つるぺた": "平胸",
  "シスター": "修女",
  "ラブラブ/あまあま": "甜蜜",
  "ささやき": "低语",
  "妊娠/孕ませ": "怀孕/授孕",
  "耳舐め": "舔耳",
  "耳かき": "掏耳",
  "添い寝": "陪睡",
  "メイド": "女仆",
  "妹": "妹妹",
  "姉": "姐姐",
  "幼なじみ": "青梅竹马",
  "巫女": "巫女",
  "狐耳": "狐耳",
  "獣耳": "兽耳",
  "猫耳": "猫耳",
  "ロリ": "萝莉",
  "巨乳": "巨乳",
  "貧乳": "贫乳",
  "中出し": "中出",
  "フェラ": "口交",
  "手コキ": "手交",
  "パイズリ": "乳交",
  "キス": "接吻",
  "催眠": "催眠",
  "調教": "调教",
  "監禁": "监禁",
  "拘束": "拘束",
  "触手": "触手",
  "NTR": "NTR",
  "寝取られ": "NTR",
  "純愛": "纯爱",
  "イチャラブ": "恩爱",
  "甘々": "甜宠",
  "罵倒": "辱骂",
  "ドS": "抖S",
  "ドM": "抖M",
  "ヤンデレ": "病娇",
  "ツンデレ": "傲娇",
  "クーデレ": "冷娇",
  "無表情": "无表情",
  "年上": "年上",
  "年下": "年下",
  "人妻": "人妻",
  "未亡人": "未亡人",
  "教師": "教师",
  "生徒": "学生",
  "同級生": "同级生",
  "先輩": "前辈",
  "後輩": "后辈",
  "彼女": "女友",
  "恋人": "恋人",
  "結婚": "结婚",
  "同棲": "同居",
  "日常": "日常",
  "ファンタジー": "奇幻",
  "異世界": "异世界",
  "魔法": "魔法",
  "学園": "学园",
  "制服": "制服",
  "水着": "泳装",
  "下着": "内衣",
  "ストッキング": "丝袜",
  "ニーソックス": "过膝袜",
  "白タイツ": "白丝",
  "黒タイツ": "黑丝",
  "バニーガール": "兔女郎",
  "ナース": "护士",
  "メガネ": "眼镜",
  "ツインテール": "双马尾",
  "ポニーテール": "马尾",
  "ロングヘア": "长发",
  "ショートヘア": "短发",
  "金髪": "金发",
  "銀髪": "银发",
  "黒髪": "黑发",
  "白髪": "白发",
  "褐色肌": "黑皮",
  "日焼け": "晒痕",
  "汗": "汗",
  "唾液": "唾液",
  "母乳": "母乳",
  "授乳": "哺乳",
  "赤ちゃんプレイ": "婴儿play",
  "おねショタ": "姐弟",
  "ショタ": "正太",
  "男の娘": "男娘",
  "女装": "女装",
  "百合": "百合",
  "レズ": "女同",
  "ハーレム": "后宫",
  "逆ハーレム": "逆后宫",
  "3P・4P": "3P/4P",
  "複数プレイ": "多人",
  "輪姦": "轮奸",
  "痴漢": "痴汉",
  "露出": "露出",
  "野外": "户外",
  "温泉": "温泉",
  "風呂": "洗澡",
  "シャワー": "淋浴",
  "マッサージ": "按摩",
  "エステ": "美容按摩",
  "看病": "照顾病人",
  "おやすみ": "晚安",
  "子守唄": "摇篮曲",
  "読み聞かせ": "朗读",
  "朗読": "朗读",
  "ボイス": "语音",
  "音声": "音声",
  "効果音": "音效",
  "環境音": "环境音",
  "雨音": "雨声",
  "心音": "心跳声",
  "呼吸": "呼吸",
  "吐息": "吐息",
  "囁き": "耳语",
  "耳元": "耳边",
  "耳責め": "耳部责罚",
  "舐め": "舔",
  "吸う": "吸吮",
  "噛む": "咬",
  "くすぐり": "挠痒",
  "焦らし": "挑逗",
  "寸止め": "寸止",
  "射精管理": "射精管理",
  "オナニー": "自慰",
  "オナサポ": "自慰辅助",
  "JOI": "JOI",
  "カウントダウン": "倒计时",
  "ご奉仕": "侍奉",
  "奉仕": "侍奉",
  "主従": "主从",
  "奴隷": "奴隶",
  "ご主人様": "主人",
  "お兄ちゃん": "哥哥",
  "お姉ちゃん": "姐姐",
  "ママ": "妈妈",
  "お母さん": "母亲",
  "サキュバス": "魅魔",
  "悪魔": "恶魔",
  "天使": "天使",
  "エルフ": "精灵",
  "吸血鬼": "吸血鬼",
  "魔女": "魔女",
  "お姫様": "公主",
  "女王様": "女王",
  "令嬢": "大小姐",
  "お嬢様": "大小姐",
  "アイドル": "偶像",
  "Vtuber": "VTuber",
  "配信者": "主播",
  "ゲーマー": "游戏玩家",
  "バーチャル": "虚拟",
  "動画付き": "带视频",
  "特典付き": "带特典",
  "KU100": "KU100",
  "ハイレゾ": "高解析",
  "高音質": "高音质",
  "長時間": "长时长",
  "シリーズ": "系列",
  "続編": "续作",
  "前編": "前篇",
  "後編": "后篇",
  "完結編": "完结篇",
  "High School": "高中",
  "School Life Comedy": "校园日常喜剧",
  "Romance": "恋爱",
  "Male Protagonist": "男主角",
  "Female Protagonist": "女主角",
  "Loli Heroine": "萝莉女主角",
  "Student Council": "学生会",
  "Otaku Protagonist": "宅男主角",
  "Bondage": "束缚",
  "Multiple Endings": "多结局",
  "Slice of Life": "日常",
  "Slice of Life Comedy": "日常喜剧",
  "Comedy": "喜剧",
  "Drama": "剧情",
  "Sexual Content": "H内容",
  "Catgirl Heroine": "猫娘女主角",
  "Maid Heroine": "女仆女主角",
  "Sister Heroine": "妹妹女主角",
  "Older Sister Heroine": "姐姐女主角",
  "Childhood Friend Heroine": "青梅竹马女主角",
  "School": "学校",
  "University": "大学",
  "Teacher Heroine": "老师女主角",
  "Nurse Heroine": "护士女主角",
  "Miko Heroine": "巫女女主角",
  "Fox Girl Heroine": "狐娘女主角",
  "Elf Heroine": "精灵女主角",
  "Demon Girl Heroine": "恶魔娘女主角",
  "Vampire Heroine": "吸血鬼女主角",
  "Witch Heroine": "魔女女主角",
  "Princess Heroine": "公主女主角",
  "Nakige": "催泪",
  "Utsuge": "致郁",
  "Moe": "萌",
  "Pure Love Story": "纯爱",
  "Netorare": "NTR",
  "Netori": "寝取",
  "Harem Ending": "后宫结局",
  "Single Ending": "单结局",
  "True Ending": "真结局",
  "Bad Ending": "坏结局",
  "Virgin Heroine": "处女女主角",
  "Big Breasts": "巨乳",
  "Small Breasts": "小胸",
  "Flat Chest": "贫乳",
  "Glasses Heroine": "眼镜娘",
  "Twin Tail": "双马尾",
  "Ponytail": "单马尾",
  "Long Hair": "长发",
  "Short Hair": "短发",
  "Blonde Hair": "金发",
  "White Hair": "白发",
  "Black Hair": "黑发",
  "Blue Hair": "蓝发",
  "Pink Hair": "粉发",
  "Red Hair": "红发",
  "Brown Hair": "棕发",
  "Tsundere Heroine": "傲娇女主角",
  "Yandere Heroine": "病娇女主角",
  "Kuudere Heroine": "冷娇女主角",
  "Dandere Heroine": "怕生女主角",
  "Genki Girl": "元气少女",
  "Trap Heroine": "男娘女主角",
  "Otokonoko Protagonist": "男娘主角",
  "Cross-dressing": "女装",
  "Swimsuit": "泳装",
  "School Uniform": "校服",
  "Maid Uniform": "女仆装",
  "Stockings": "丝袜",
  "Pantyhose": "连裤袜",
  "Thigh Highs": "过膝袜",
  "Fantasy": "奇幻",
  "Science Fiction": "科幻",
  "Horror": "恐怖",
  "Mystery": "悬疑",
  "Action": "动作",
  "Adventure": "冒险",
  "Countryside": "田园",
  "Island": "海岛",
  "Summer": "夏日",
  "Winter": "冬日",
  "Christmas": "圣诞节",
  "Valentine's Day": "情人节",
  "Cafe": "咖啡馆",
  "Restaurant": "餐厅",
  "Family": "家庭",
  "Brother/Sister Romance": "兄妹恋爱",
  "Blood-related Brother/Sister Incest": "血亲兄妹乱伦",
  "Non-blood-related Brother/Sister Incest": "非血亲兄妹乱伦",
  "Protagonist's Senpai as a Heroine": "前辈女主角",
  "Protagonist's Non-blood-related Sister as a Heroine": "非血亲妹妹女主角",
  "Genius Heroine": "天才女主角",
  "Non-human Heroine": "非人女主角",
  "Robot Heroine": "机器人女主角",
  "Voice Acting": "有配音",
  "Partial Voice Acting": "部分语音",
  "No Voice Acting": "无语音",
  "Japanese Voice Acting": "日语语音",
  "Animated Scenes": "动态CG",
  "Animated Sprites": "动态立绘",
  "Choices": "选项",
  "No Choices": "无选项",
  "Linear Plot": "线性剧情",
  "Branching Plot": "分支剧情",
  "Map Movement": "地图移动",
  "Minigames": "小游戏",
  "Ending List": "结局列表",
  "CG Gallery": "CG鉴赏",
  "Music Gallery": "音乐鉴赏",
  "Scene Replay": "场景回想",
  "Backlog": "历史文本",
  "Autoplay": "自动播放",
  "Text Skip": "文本跳过",
  "Pure Love": "纯爱",
  "Nukige": "拔作",
  "Story Focused": "剧情作",
  "Plot Focused": "剧情作",
  "School Life": "校园日常",
  "School Setting": "校园",
  "Academy": "学园",
  "Club Activity": "部活",
  "Club Activities": "部活",
  "Hot Spring": "温泉",
  "Onsen": "温泉",
  "Festival": "祭典",
  "Shrine": "神社",
  "Another World": "异世界",
  "Isekai": "异世界",
  "Magic": "魔法",
  "Battle": "战斗",
  "Detective": "推理",
  "Suspense": "悬疑",
  "Thriller": "惊悚",
  "Mecha": "机甲",
  "Cyberpunk": "赛博朋克",
  "Post-apocalyptic": "末日",
  "Apocalypse": "末日",
  "Healing": "治愈",
  "Heartwarming": "治愈",
  "Tearjerker": "催泪",
  "Funny": "搞笑",
  "Daily Life": "日常",
  "Confession": "告白",
  "Kiss": "接吻",
  "Kissing": "接吻",
  "First Kiss": "初吻",
  "Yuri": "百合",
  "Girls' Love": "百合",
  "Lesbian": "女同",
  "Harem": "后宫",
  "Reverse Harem": "逆后宫",
  "Tentacles": "触手",
  "Hypnosis": "催眠",
  "Training": "调教",
  "Sadomasochism": "SM",
  "BDSM": "SM",
  "Rape": "强奸",
  "Mind Control": "洗脑",
  "Brainwashing": "洗脑",
  "Corruption": "堕落",
  "Ahegao": "阿黑颜",
  "Paizuri": "乳交",
  "Fellatio": "口交",
  "Cunnilingus": "舔阴",
  "Anal Sex": "肛交",
  "Creampie": "中出",
  "Pregnancy": "怀孕",
  "Impregnation": "受孕",
  "Lactation": "泌乳",
  "Masturbation": "自慰",
  "Exhibitionism": "露出",
  "Voyeurism": "偷窥",
  "Chikan": "痴汉",
  "Molestation": "猥亵",
  "Prostitution": "卖淫",
  "Sex Slave": "性奴",
  "Slave": "奴隶",
  "Maid": "女仆",
  "Catgirl": "猫娘",
  "Miko": "巫女",
  "Fox Girl": "狐娘",
  "Otokonoko": "男娘",
  "Trap": "男娘",
  "Femboy": "男娘",
  "Crossdressing": "女装",
  "Cross-dressing Protagonist": "女装主角",
  "Sister": "妹妹",
  "Younger Sister": "妹妹",
  "Older Sister": "姐姐",
  "Childhood Friend": "青梅竹马",
  "Loli": "萝莉",
  "Onee-san": "御姐",
  "Older Woman": "御姐",
  "Mature Woman": "熟女",
  "Milf": "熟女",
  "Married Woman": "人妻",
  "Wife": "妻子",
  "Widow": "未亡人",
  "Mother": "母亲",
  "Daughter": "女儿",
  "Aunt": "阿姨",
  "Cousin": "表亲",
  "Niece": "侄女",
  "Grandmother": "祖母",
  "Teacher": "老师",
  "Student": "学生",
  "Classmate": "同学",
  "Senpai": "前辈",
  "Kouhai": "后辈",
  "Nurse": "护士",
  "Doctor": "医生",
  "Police": "警察",
  "Detective Heroine": "侦探女主角",
  "Idol": "偶像",
  "Idol Heroine": "偶像女主角",
  "Singer": "歌手",
  "Artist": "艺术家",
  "Writer": "作家",
  "Princess": "公主",
  "Queen": "女王",
  "Elf": "精灵",
  "Demon": "恶魔",
  "Angel": "天使",
  "Vampire": "吸血鬼",
  "Witch": "魔女",
  "Magical Girl": "魔法少女",
  "Goddess": "女神",
  "Ghost": "幽灵",
  "Zombie": "僵尸",
  "Alien": "外星人",
  "Android": "机器人",
  "Robot": "机器人",
  "AI": "人工智能",
  "Cyborg": "改造人",
  "Monster Girl": "魔物娘",
  "Slime Girl": "史莱姆娘",
  "Dragon Girl": "龙娘",
  "Bunny Girl": "兔女郎",
  "Dog Girl": "犬娘",
  "Wolf Girl": "狼娘",
  "Cow Girl": "牛娘",
  "Succubus": "魅魔",
  "Fairy": "妖精",
  "Mermaid": "人鱼",
  "Harpy": "哈比",
  "Lamia": "拉米亚",
  "Arachne": "蜘蛛娘",
  "Tsundere": "傲娇",
  "Yandere": "病娇",
  "Kuudere": "冷娇",
  "Dandere": "怕生",
  "Deredere": "甜宠",
  "Himedere": "公主病",
  "Kamidere": "神娇",
  "Bakadere": "笨蛋",
  "Dojikko": "天然呆",
  "Airhead": "天然呆",
  "Shy Heroine": "害羞女主角",
  "Tomboy": "假小子",
  "Tomboy Heroine": "假小子女主角",
  "Ojousama": "大小姐",
  "Rich Girl": "大小姐",
  "Poor Heroine": "贫穷女主角",
  "Sickly Heroine": "病弱女主角",
  "Blind Heroine": "盲人女主角",
  "Mute Heroine": "哑巴女主角",
  "Wheelchair": "轮椅",
  "Glasses": "眼镜",
  "Twin Tails": "双马尾",
  "Twintails": "双马尾",
  "Hime Cut": "姬发式",
  "Ahoge": "呆毛",
  "Freckles": "雀斑",
  "Mole": "痣",
  "Tan Skin": "黑皮",
  "Dark Skin": "黑皮",
  "Pale Skin": "白皮",
  "Big Ass": "巨臀",
  "Thick Thighs": "粗腿",
  "Long Legs": "长腿",
  "Navel": "肚脐",
  "Armpit": "腋下",
  "Barefoot": "裸足",
  "Feet": "足",
  "Footjob": "足交",
  "Uniform": "制服",
  "Sailor Uniform": "水手服",
  "Blazer Uniform": "西式校服",
  "Gym Uniform": "体操服",
  "Bloomers": "灯笼裤",
  "Bikini": "比基尼",
  "School Swimsuit": "死库水",
  "One-piece Swimsuit": "连体泳装",
  "Apron": "围裙",
  "Naked Apron": "裸体围裙",
  "Kimono": "和服",
  "Yukata": "浴衣",
  "Cheongsam": "旗袍",
  "China Dress": "旗袍",
  "Bunny Suit": "兔女郎装",
  "Nurse Uniform": "护士服",
  "Police Uniform": "警服",
  "Military Uniform": "军服",
  "Lingerie": "内衣",
  "Underwear": "内衣",
  "Bra": "胸罩",
  "Panties": "内裤",
  "Shimapan": "条纹内裤",
  "White Stockings": "白丝",
  "Black Stockings": "黑丝",
  "Fishnet Stockings": "网袜",
  "Garter Belt": "吊带袜",
  "High Heels": "高跟鞋",
  "Boots": "长靴",
  "Island Setting": "海岛",
  "Rural Setting": "乡下",
  "Urban Setting": "都市",
  "City": "城市",
  "Village": "村庄",
  "Castle": "城堡",
  "Dungeon": "地牢",
  "Spaceship": "宇宙飞船",
  "Space": "宇宙",
  "Future": "未来",
  "Past": "过去",
  "Historical": "历史",
  "Medieval": "中世纪",
  "Edo Period": "江户时代",
  "Meiji Period": "明治时代",
  "Showa Period": "昭和时代",
  "World War II": "二战",
  "War": "战争",
  "Military": "军事",
  "Politics": "政治",
  "Religion": "宗教",
  "Mythology": "神话",
  "Folklore": "民间传说",
  "Urban Fantasy": "都市奇幻",
  "Dark Fantasy": "黑暗奇幻",
  "High Fantasy": "高魔奇幻",
  "Low Fantasy": "低魔奇幻",
  "Science Fantasy": "科幻奇幻",
  "Time Travel": "时间旅行",
  "Time Loop": "时间循环",
  "Parallel World": "平行世界",
  "Virtual Reality": "虚拟现实",
  "Game World": "游戏世界",
  "Survival": "生存",
  "Death Game": "死亡游戏",
  "Murder Mystery": "谋杀推理",
  "Locked Room": "密室",
  "Ghost Story": "怪谈",
  "Supernatural": "超自然",
  "Occult": "神秘学",
  "Curse": "诅咒",
  "Possession": "附身",
  "Reincarnation": "转生",
  "Immortality": "不死",
  "Vampirism": "吸血",
  "Childhood Promise": "儿时约定",
  "Transfer Student": "转学生",
  "New Student": "转学生",
  "Living Together": "同居",
  "Cohabitation": "同居",
  "Shared House": "合住",
  "Dormitory": "宿舍",
  "Boarding School": "寄宿学校",
  "All-girls School": "女校",
  "Girls' School": "女校",
  "Coed School": "男女同校",
  "Private School": "私立学校",
  "Magic School": "魔法学校",
  "Summer Vacation": "暑假",
  "Winter Vacation": "寒假",
  "School Festival": "学园祭",
  "Cultural Festival": "文化祭",
  "Sports Festival": "体育祭",
  "Field Trip": "修学旅行",
  "School Trip": "修学旅行",
  "Graduation": "毕业",
  "Entrance Ceremony": "入学式",
  "Valentine": "情人节",
  "White Day": "白色情人节",
  "Halloween": "万圣节",
  "New Year": "新年",
  "Birthday": "生日",
  "Wedding": "婚礼",
  "Marriage": "结婚",
  "Divorce": "离婚",
  "Breakup": "分手",
  "Unrequited Love": "单恋",
  "Love Triangle": "三角恋",
  "Childhood Friend Romance": "青梅竹马恋爱",
  "Teacher Romance": "师生恋",
  "Student-Teacher Romance": "师生恋",
  "Office Romance": "办公室恋爱",
  "Workplace": "职场",
  "Office Lady": "OL",
  "Salaryman": "上班族",
  "Part-time Job": "打工",
  "Cafe Setting": "咖啡馆",
  "Maid Cafe": "女仆咖啡馆",
  "Restaurant Setting": "餐厅",
  "Bar": "酒吧",
  "Hotel": "酒店",
  "Hospital": "医院",
  "Library": "图书馆",
  "Bookstore": "书店",
  "Convenience Store": "便利店",
  "Train": "电车",
  "Beach": "海滩",
  "Pool": "泳池",
  "Mountain": "山",
  "Forest": "森林",
  "Snow": "雪",
  "Rain": "雨",
  "Sea": "海",
  "Sky": "天空",
  "Incest": "乱伦",
  "Mother/Son Incest": "母子乱伦",
  "Father/Daughter Incest": "父女乱伦",
  "Sister/Sister Incest": "姐妹乱伦",
  "Brother/Brother Incest": "兄弟乱伦",
  "Aunt/Nephew Incest": "姨甥乱伦",
  "Cousin Incest": "表亲乱伦",
  "Twincest": "双子乱伦",
  "Twin Sister Heroine": "双胞胎妹妹女主角",
  "Twins": "双胞胎",
  "Virgin Protagonist": "处男主角",
  "Non-virgin Heroine": "非处女主角",
  "Defloration": "破处",
  "First Time": "初体验",
  "Sex Toys": "情趣用品",
  "Vibrator": "跳蛋",
  "Dildo": "假阳具",
  "Collar": "项圈",
  "Leash": "牵绳",
  "Blindfold": "眼罩",
  "Gag": "口塞",
  "Whipping": "鞭打",
  "Spanking": "打屁股",
  "Humiliation": "羞辱",
  "Degradation": "贬低",
  "Pet Play": "宠物扮演",
  "Master/Slave": "主奴",
  "Domination": "支配",
  "Submission": "服从",
  "Femdom": "女攻",
  "Maledom": "男攻",
  "Full Voice Acting": "全语音",
  "Protagonist Voice Acting": "主角有语音",
  "No Protagonist Voice Acting": "主角无语音",
  "Partial Voice": "部分语音",
  "BGM": "BGM",
  "Opening Movie": "OP",
  "Ending Movie": "ED",
  "Opening Theme": "OP",
  "Ending Theme": "ED",
  "Insert Song": "插入歌",
  "Character Song": "角色歌",
  "Soundtrack": "原声集",
  "Voice Actor": "声优",
  "Seiyuu": "声优",
  "Sprite": "立绘",
  "Standing Sprite": "立绘",
  "CG": "CG",
  "HCG": "HCG",
  "Event CG": "事件CG",
  "Sex Scene": "H场景",
  "H Scene": "H场景",
  "Animated H Scene": "动态H场景",
  "Live2D": "Live2D",
  "E-mote": "E-mote",
  "Spine": "Spine动画",
  "3D Graphics": "3D画面",
  "2D Graphics": "2D画面",
  "Pixel Art": "像素风",
  "Chibi": "Q版",
  "Super Deformed": "Q版",
  "Kinetic Novel": "无选项小说",
  "Visual Novel": "视觉小说",
  "Adventure Game": "冒险游戏",
  "Simulation": "模拟",
  "Raising Simulation": "养成模拟",
  "Dating Sim": "恋爱模拟",
  "RPG": "RPG",
  "Strategy": "策略",
  "Puzzle": "益智",
  "Action Game": "动作游戏",
  "Shooting": "射击",
  "Fighting": "格斗",
  "Racing": "赛车",
  "Sports": "运动",
  "Card Game": "卡牌",
  "Board Game": "桌游",
  "Rhythm Game": "音游",
  "Horror Game": "恐怖游戏",
  "Survival Horror": "生存恐怖",
  "Multiple Protagonists": "多主角",
  "Single Protagonist": "单主角",
  "Female Protagonist Only": "女主角",
  "Male Protagonist Only": "男主角",
  "Customizable Protagonist": "可自定义主角",
  "Nameable Protagonist": "可改名主角",
  "Silent Protagonist": "沉默主角",
  "Voiced Protagonist": "主角有语音",
  "Unvoiced Protagonist": "主角无语音",
  "Adult Protagonist": "成年主角",
  "Teen Protagonist": "少年主角",
  "Child Protagonist": "儿童主角",
  "Old Protagonist": "老年主角",
  "Good Ending": "好结局",
  "Normal Ending": "普通结局",
  "Grand Ending": "大结局",
  "Marriage Ending": "结婚结局",
  "Death Ending": "死亡结局",
  "Open Ending": "开放式结局",
  "Cliffhanger": "悬念结局",
  "After Story": "后日谈",
  "Sequel": "续作",
  "Prequel": "前传",
  "Spin-off": "外传",
  "Remake": "重制",
  "Remaster": "复刻",
  "Fan Disc": "FANDISC",
  "Expansion": "扩展包",
  "DLC": "DLC",
  "English Translation": "英文版",
  "Chinese Translation": "中文版",
  "Official Translation": "官方汉化",
  "Fan Translation": "民间汉化",
  "Machine Translation": "机翻",
  "Uncensored": "无修正",
  "Censored": "有修正",
  "Mosaic": "马赛克",
  "Decensored": "去码",
};

/// Drop machine-translated / unranked Chinese titles (rank not 1-3).
/// Returns true if changed. Title then falls back to original until
/// ensureOfficialNames finds official/folk Chinese.
bool sanitizeTitleZh(Json w) {
  if (asStr(w['titleZh']).isNotEmpty && titleZhRankOf(w) >= 9) {
    w['titleZh'] = '';
    w['titleZhRank'] = 9;
    return true;
  }
  return false;
}

int titleZhRankOf(Json w) {
  if (asStr(w['titleZh']).isEmpty) return 9;
  final r = asInt(w['titleZhRank']);
  return r >= 1 && r <= 3 ? r : 9; // rank>=4/missing = MT or unknown: never trusted
}

/// 简介同理: Chinese description beats foreign original (MT only after).
bool isChineseText(String t) => t.trim().isNotEmpty && detectScript(t) == 'zh';

bool _isHanOnly(String s) =>
    RegExp(r'[\u4e00-\u9fff]').hasMatch(s) &&
    !RegExp(r'[\u3040-\u30ff]').hasMatch(s);

String officialZhFromBangumi(String nameCn, Map<String, String> info) {
  if (nameCn.trim().isNotEmpty) return nameCn.trim();
  for (final key in ['中文名', '别名', '別名']) {
    final blob = info[key] ?? '';
    for (final part in blob.split(RegExp(r'\s*/\s*|、|，|,'))) {
      final a = part.trim();
      if (a.length >= 2 && _isHanOnly(a)) return a;
    }
  }
  return '';
}

/// Batch-fetch official Chinese titles for library records missing titleZh.
/// Returns id(vndb/bangumi) -> official zh. VNDB batch first, Bangumi fills.
Future<Map<String, (String, int)>> fetchOfficialZh(
    List<String> vndbIds, List<String> bangumiIds) async {
  final out = <String, (String, int)>{};
  final vids = vndbIds.where((e) => RegExp(r'^v\d+$').hasMatch(e)).toSet().toList();
  for (var i = 0; i < vids.length; i += 20) {
    final chunk = vids.sublist(i, i + 20 > vids.length ? vids.length : i + 20);
    final j = await httpPostJson('https://api.vndb.org/kana/vn', {
      'filters': ['or', for (final id in chunk) ['id', '=', id]],
      'fields': 'id,titles.lang,titles.title,titles.official',
      'results': 20,
    });
    if (j is Map) {
      for (final e in asList(j['results'])) {
        final m = asJson(e);
        final zh = officialZhFromTitles(m['titles']);
        if (zh.isNotEmpty) {
          out[asStr(m['id'])] = (zh, officialZhRankFromTitles(m['titles']));
        }
      }
    }
  }
  for (final id in bangumiIds.toSet().take(10)) {
    if (!RegExp(r'^\d+$').hasMatch(id)) continue;
    final d = await httpGetJson('https://api.bgm.tv/v0/subjects/$id')
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
    if (d is! Map) continue;
    final dj = asJson(d);
    final info = <String, String>{};
    for (final e in asList(dj['infobox'])) {
      final m = asJson(e);
      final v = m['value'];
      info[asStr(m['key'])] = v is List
          ? v.map((x) => x is Map ? asStr(asJson(x)['v']) : asStr(x)).join(' / ')
          : asStr(v);
    }
    final zh = officialZhFromBangumi(asStr(dj['name_cn']), info);
    if (zh.isNotEmpty) out[id] = (zh, 3); // Bangumi = 民间汉化名
  }
  return out;
}

// ---- BL / 男同 filter (otokonoko/男娘/trap/femboy explicitly kept) ----
const Set<String> kBlockedTagIds = {
  'g83', // Male on Male Sex (Yaoi)
  'g98', // Boy x Boy Romance (Boys Love / Shounen Ai)
  'g2002', 'g3065', 'g1170', // BL only / Yaoi only / Bara
  'g738', 'g1328', 'g1820', 'g2047', 'g2656',
};
final RegExp _blockedTagRe = RegExp(
    r"yaoi|boys?'?\s*love|boy\s*x\s*boy|male\s+on\s+male|shounen\s*ai|shonen\s*ai|"
    r"(^|[^a-z])bara([^a-z]|$)|(^|[^a-z])bl([^a-z]|$)|耽美|男同|男男|ボーイズラブ|やおい",
    caseSensitive: false);
bool isBlockedTagName(String name) {
  final n = name.trim();
  if (n.isEmpty) return false;
  // 男娘系保留: never block otokonoko/trap/femboy/cross-dressing tags,
  // incl. "Male on Trap" / "Trap on Male".
  if (RegExp(r'otokonoko|otoko no ko|trap|femboy|tomgirl|sissy|cross.?dress|男の娘|男娘|伪娘|偽娘',
          caseSensitive: false)
      .hasMatch(n)) {
    return false;
  }
  return _blockedTagRe.hasMatch(n);
}

bool isBlockedWork(Json w) {
  if (asBool(w['blocked'])) return true;
  for (final m in tagsMetaOf(w)) {
    if (kBlockedTagIds.contains(m['id'])) return true;
    if (isBlockedTagName(m['name'] ?? '')) return true;
  }
  return asStrList(w['tags']).any(isBlockedTagName);
}

List<Json> filterBlocked(List<Json> list) =>
    list.where((w) => !isBlockedWork(w)).toList();

bool _sameTitle(String a, String b) {
  if (a == b) return true;
  final minLen = a.length < b.length ? a.length : b.length;
  if (minLen < 5) return false;
  if (!(a.startsWith(b) || b.startsWith(a))) return false;
  final rest = a.length > b.length ? a.substring(b.length) : b.substring(a.length);
  return !RegExp(r'[^\x00-\x7f]').hasMatch(rest);
}

/// Merge search candidates: same normalized title + same/unknown year = one
/// entry, multi-source badges, fields complement each other.
List<Json> mergeResults(List<Json> list) {
  final out = <Json>[];
  for (final r in list) {
    final keys = [r['title'], r['titleZh'], r['altTitle']]
        .map(normTitle)
        .where((e) => e.isNotEmpty)
        .toList();
    final year = workYear(r);
    Json? hit;
    for (final o in out) {
      final oy = workYear(o);
      if (year.isNotEmpty && oy.isNotEmpty && year != oy) continue;
      final okeys = [o['title'], o['titleZh'], o['altTitle']]
          .map(normTitle)
          .where((e) => e.isNotEmpty);
      if (okeys.any((k) => keys.any((x) => _sameTitle(k, x)))) {
        hit = o;
        break;
      }
    }
    if (hit == null) {
      out.add(r);
    } else {
      final srcs = asStrList(hit['sources']);
      for (final s in asStrList(r['sources'])) {
        if (!srcs.contains(s)) srcs.add(s);
      }
      hit['sources'] = srcs;
      hit['externalIds'] = {...asJson(r['externalIds']), ...asJson(hit['externalIds'])};
      if (titleZhRankOf(r) < titleZhRankOf(hit)) {
        hit['titleZh'] = r['titleZh'];
        hit['titleZhRank'] = titleZhRankOf(r);
      }
      if (isChineseText(asStr(r['description'])) &&
          !isChineseText(asStr(hit['description']))) {
        hit['description'] = r['description'];
      }
      for (final f in ['altTitle', 'coverUrl', 'coverFull', 'developer', 'releaseDate', 'description']) {
        if (asStr(hit[f]).isEmpty && asStr(r[f]).isNotEmpty) hit[f] = r[f];
      }
      final tags = asStrList(hit['tags']);
      for (final t in asStrList(r['tags'])) {
        if (!tags.contains(t)) tags.add(t);
      }
      hit['tags'] = tags;
      hit['tagsMeta'] = mergeTagsMeta(hit['tagsMeta'], r['tagsMeta']);
      hit['nsfw'] = asBool(hit['nsfw']) || asBool(r['nsfw']);
      hit['blocked'] = asBool(hit['blocked']) || asBool(r['blocked']);
      hit['_ts'] = asInt(hit['_ts']) > asInt(r['_ts']) ? hit['_ts'] : r['_ts'];
      hit['_bonus'] = asInt(hit['_bonus']) > asInt(r['_bonus']) ? hit['_bonus'] : r['_bonus'];
      hit['score'] =
          asDouble(hit['score']) > asDouble(r['score']) ? hit['score'] : r['score'];
      if (r['galClass'] == 'gal') hit['galClass'] = 'gal';
      syncTagFields(hit);
    }
  }
  return out;
}

bool sameWork(Json a, Json b) {
  final ya = workYear(a), yb = workYear(b);
  if (ya.isNotEmpty && yb.isNotEmpty && ya != yb) return false;
  final ka = [normTitle(a['title']), normTitle(a['titleZh'])]
      .where((e) => e.isNotEmpty)
      .toSet();
  return [normTitle(b['title']), normTitle(b['titleZh'])]
      .any((k) => k.isNotEmpty && ka.contains(k));
}

Json mergeWorkInto(Json hit, Json r) {
  final srcs = asStrList(hit['sources']);
  for (final s in asStrList(r['sources'])) {
    if (!srcs.contains(s)) srcs.add(s);
  }
  hit['sources'] = srcs;
  hit['externalIds'] = {...asJson(r['externalIds']), ...asJson(hit['externalIds'])};
  if (titleZhRankOf(r) < titleZhRankOf(hit)) {
    hit['titleZh'] = r['titleZh'];
    hit['titleZhRank'] = titleZhRankOf(r);
  }
  if (isChineseText(asStr(r['description'])) &&
      !isChineseText(asStr(hit['description']))) {
    hit['description'] = r['description'];
  }
  for (final f in ['coverUrl', 'coverFull', 'developer', 'releaseDate', 'description', 'externalUrl']) {
    if (asStr(hit[f]).isEmpty && asStr(r[f]).isNotEmpty) hit[f] = r[f];
  }
  final tags = asStrList(hit['tags']);
  for (final t in asStrList(r['tags'])) {
    if (!tags.contains(t)) tags.add(t);
  }
  hit['tags'] = tags;
  hit['tagsMeta'] = mergeTagsMeta(hit['tagsMeta'], r['tagsMeta']);
  hit['nsfw'] = asBool(hit['nsfw']) || asBool(r['nsfw']);
  hit['blocked'] = asBool(hit['blocked']) || asBool(r['blocked']);
  if (asDouble(hit['score']) <= 0 && asDouble(r['score']) > 0) hit['score'] = r['score'];
  syncTagFields(hit);
  return hit;
}

List<Json> mergeDevWorks(List<Json> list) {
  final out = <Json>[];
  for (final r in list) {
    Json? hit;
    for (final o in out) {
      final idsMatch = asJson(r['externalIds']).entries.any((e) =>
          asStr(e.value).isNotEmpty &&
          asStr(asJson(o['externalIds'])[e.key]) == asStr(e.value));
      if (sameWork(o, r) || idsMatch) {
        hit = o;
        break;
      }
    }
    if (hit != null) {
      mergeWorkInto(hit, r);
    } else {
      out.add(r);
    }
  }
  return out;
}

// ---------- HTTP ----------

final HttpClient _http = HttpClient()
  ..connectionTimeout = const Duration(seconds: 6)
  ..userAgent = 'SakuraLog/4.0 (Android)';

Future<String?> httpGetText(String url, {Map<String, String>? headers}) async {
  try {
    final req = await _http.getUrl(Uri.parse(url));
    headers?.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 8));
    final body = await res.transform(utf8.decoder).join();
    return res.statusCode >= 200 && res.statusCode < 300 ? body : null;
  } catch (_) {
    return null;
  }
}

Future<dynamic> httpGetJson(String url, {Map<String, String>? headers}) async {
  final body = await httpGetText(url, headers: headers);
  if (body == null) return null;
  try {
    return jsonDecode(body);
  } catch (_) {
    return null;
  }
}

Future<dynamic> httpPostJson(String url, dynamic payload,
    {Map<String, String>? headers}) async {
  try {
    final req = await _http.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType.json;
    headers?.forEach(req.headers.set);
    req.write(jsonEncode(payload));
    final res = await req.close().timeout(const Duration(seconds: 8));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    return jsonDecode(body);
  } catch (_) {
    return null;
  }
}

/// Raw request returning (status, body) — used by sync.
Future<(int, String)> httpRaw(String method, String url,
    {String? body, Map<String, String>? headers}) async {
  try {
    final req = await _http
        .openUrl(method, Uri.parse(url))
        .timeout(const Duration(seconds: 20));
    headers?.forEach(req.headers.set);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 30));
    return (res.statusCode, text);
  } catch (_) {
    return (0, '');
  }
}

/// Fallback: records with no source id — search VNDB by original title,
/// exact alttitle/title match only.
Future<Map<String, (String, int)>> fetchOfficialZhByTitle(List<String> titles) async {
  final out = <String, (String, int)>{};
  for (final t in titles.toSet().take(10)) {
    if (t.trim().isEmpty) continue;
    final j = await httpPostJson('https://api.vndb.org/kana/vn', {
      'filters': ['search', '=', t],
      'fields': 'id,title,alttitle,titles.lang,titles.title,titles.official',
      'results': 5,
    });
    if (j is Map) {
      for (final e in asList(j['results'])) {
        final m = asJson(e);
        if (asStr(m['alttitle']) == t || asStr(m['title']) == t) {
          final zh = officialZhFromTitles(m['titles']);
          if (zh.isNotEmpty) out[t] = (zh, officialZhRankFromTitles(m['titles']));
          break;
        }
      }
    }
  }
  return out;
}

// ---------- search sources ----------

Json baseWork(String sourceName_, String id, String url) => {
      'title': '',
      'titleZh': '',
      'altTitle': '',
      'coverUrl': '',
      'developer': '',
      'voiceActors': <String>[],
      'releaseDate': '',
      'description': '',
      'tags': <String>[],
      'tagsMeta': <dynamic>[],
      'nsfw': false,
      'sources': [sourceName_],
      'externalIds': {sourceKey(sourceName_) ?? sourceName_.toLowerCase(): id},
      'externalUrl': url,
      'galClass': 'unknown',
      '_bonus': 0,
      'score': 0,
    };

List<Map<String, String>> tagsMetaFromVndb(dynamic tags) {
  final out = <Map<String, String>>[];
  for (final e in asList(tags).take(12)) {
    final m = asJson(e);
    final name = asStr(m['name']);
    if (name.isEmpty) continue;
    out.add({'id': asStr(m['id']), 'name': name, 'category': asStr(m['category'])});
  }
  return out;
}

Json vndbWork(Json x) {
  final devs = asList(x['developers']).map((d) => asStr(asJson(d)['name'])).join(' / ');
  final image = asJson(x['image']);
  final tags = asList(x['tags']).take(8).map((t) => asStr(asJson(t)['name'])).toList();
  final r = baseWork('VNDB', asStr(x['id']), 'https://vndb.org/${asStr(x['id'])}');
  r.addAll({
    'title': asStr(x['alttitle']).isNotEmpty ? asStr(x['alttitle']) : asStr(x['title']),
    'titleZh': officialZhFromTitles(x['titles']),
    'titleZhRank': officialZhRankFromTitles(x['titles']),
    'altTitle': asStr(x['title']),
    'coverUrl': asStr(image['thumbnail']).isNotEmpty
        ? asStr(image['thumbnail'])
        : asStr(image['url']),
    'coverFull': asStr(image['url']),
    'tagRating': {
      for (final t in asList(x['tags']))
        asStr(asJson(t)['id']): asDouble(asJson(t)['rating'])
    },
    'releaseDate': asStr(x['released']),
    'developer': devs,
    'description': cleanDescription(x['description']),
    'tags': tags,
    'tagsMeta': tagsMetaFromVndb(x['tags']),
    'nsfw': asDouble(image['sexual']) >= 1,
    'galClass': 'gal',
    'blocked': asList(x['tags']).any((t) {
      final m = asJson(t);
      return kBlockedTagIds.contains(asStr(m['id'])) ||
          isBlockedTagName(asStr(m['name']));
    }),
    '_bonus': 25,
    'score': asDouble(x['rating']) > 0 ? asDouble(x['rating']) / 10 : 0,
  });
  syncTagFields(r);
  return r;
}

// Lite fields: description is heavy (tag page 50 works: 364KB/61s -> 15KB/2s
// measured); detail page lazy-fetches it via fetchVndbDescription.
const String _vndbFields =
    'id,title,alttitle,titles.lang,titles.title,titles.official,image.url,image.thumbnail,image.sexual,rating,released,developers.name,tags.id,tags.name,tags.category,tags.rating';

Future<List<Json>> searchVndb(String kw, bool nsfwOn) async {
  final filters = [
    'and',
    ['search', '=', kw],
    if (!nsfwOn)
      [
        'image',
        '=',
        ['sexual', '<', 1]
      ],
    for (final id in ['g83', 'g98', 'g2002', 'g3065', 'g1170']) ['tag', '!=', id],
  ];
  final j = await httpPostJson('https://api.vndb.org/kana/vn',
      {'filters': filters, 'fields': _vndbFields, 'results': 20});
  if (j is! Map) return [];
  return asList(j['results']).map((e) => vndbWork(asJson(e))).toList();
}

Future<List<Json>> searchBangumi(String kw) async {
  final j = await httpGetJson(
      'https://api.bgm.tv/search/subject/${Uri.encodeComponent(kw)}?type=4&responseGroup=large');
  if (j is! Map) return [];
  final list = asList(j['list']).map(asJson).where((x) => asInt(x['type']) == 4).take(10);
  final futures = list.map((x) async {
    final images = asJson(x['images']);
    var cover = asStr(images['large']).isNotEmpty ? asStr(images['large']) : asStr(images['common']);
    cover = cover.replaceFirst('http:', 'https:');
    final r = baseWork('Bangumi', asStr(x['id']), 'https://bgm.tv/subject/${asStr(x['id'])}');
    r.addAll({
      'title': asStr(x['name']),
      'titleZh': asStr(x['name_cn']),
      'titleZhRank': asStr(x['name_cn']).isNotEmpty ? 3 : 9,
      'coverUrl': cover,
      'releaseDate': asStr(x['air_date']),
      'description': cleanDescription(x['summary']),
      'score': asDouble(asJson(x['rating'])['score']),
    });
    final d = await httpGetJson('https://api.bgm.tv/v0/subjects/${asStr(x['id'])}')
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
    if (d is Map) {
      final dj = asJson(d);
      if (asInt(dj['type']) != 4) return null;
      final info = <String, String>{};
      for (final e in asList(dj['infobox'])) {
        final m = asJson(e);
        final v = m['value'];
        info[asStr(m['key'])] = v is List
            ? v.map((i) => i is Map ? asStr(asJson(i)['v']) : asStr(i)).join(' / ')
            : asStr(v);
      }
      final blob = [
        ...asStrList(dj['meta_tags']),
        ...asList(dj['tags']).map((t) => asStr(asJson(t)['name'])),
        info['游戏类型'] ?? '',
      ].join(' ');
      r['galClass'] = classifyGal(blob, info['游戏类型'] ?? '');
      if (r['galClass'] == 'nongal') return null;
      r['_bonus'] = r['galClass'] == 'gal' ? 15 : 0;
      r['developer'] = (info['开发'] ?? '').isNotEmpty ? info['开发'] : (info['游戏开发商'] ?? '');
      if (asStr(r['titleZh']).isEmpty) {
        r['titleZh'] = officialZhFromBangumi(asStr(dj['name_cn']), info);
        if (asStr(r['titleZh']).isNotEmpty) r['titleZhRank'] = 3;
      }
      r['nsfw'] = asBool(dj['nsfw']);
      r['blocked'] = [
        ...asStrList(dj['meta_tags']),
        ...asList(dj['tags']).map((t) => asStr(asJson(t)['name'])),
      ].any(isBlockedTagName);
      r['tags'] = asList(dj['tags'])
          .map((t) => asStr(asJson(t)['name']))
          .where((n) => RegExp(r'galgame|视觉小说|恋爱|乙女|美少女', caseSensitive: false).hasMatch(n))
          .take(4)
          .toList();
      if (asStr(dj['date']).isNotEmpty) r['releaseDate'] = asStr(dj['date']);
    }
    return r;
  });
  final settled = await Future.wait(futures);
  return settled.whereType<Json>().toList();
}

Future<List<Json>> searchSteam(String kw, String serverBase) async {
  // Via our Pages worker /api/steam (Visual Novel tag search + fallback).
  final base = serverBase.replaceAll(RegExp(r'/+$'), '');
  final j = await httpGetJson('$base/api/steam?term=${Uri.encodeComponent(kw)}');
  if (j is! Map) return [];
  final out = <Json>[];
  for (final e in asList(j['items'])) {
    final x = asJson(e);
    final vn = asBool(x['vn']);
    final name = asStr(x['name']);
    if (!vn && RegExp(r'体验版|試玩版|\bdemo\b', caseSensitive: false).hasMatch(name)) continue;
    final r = baseWork('Steam', asStr(x['id']),
        'https://store.steampowered.com/app/${asStr(x['id'])}');
    r.addAll({
      'title': name,
      'coverUrl': asStr(x['tiny_image']),
      'releaseDate': asStr(x['releaseDate']),
      'tags': vn ? ['Visual Novel'] : <String>[],
      'galClass': vn ? 'gal' : 'unknown',
      '_bonus': vn ? 15 : -40,
    });
    out.add(r);
  }
  return out;
}

// ---------- DLsite (ASMR) ----------
String _stripHtml(String s) => s
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&amp;', '&').replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

const _dlHeaders = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126 Safari/537.36',
  'Accept-Language': 'ja,zh-CN;q=0.8',
  'Cookie': 'adultchecked=1; locale=ja-jp',
};

/// Parse a DLsite product page (works on Japan exit; VM may be region
/// blocked, then ajax fields alone are used). Extracts 社团/声优/标签/简介.
Json parseDlsitePage(String html) {
  final out = <String, dynamic>{};
  String? grab(List<RegExp> res) {
    for (final re in res) {
      final m = re.firstMatch(html);
      if (m != null) {
        final v = _stripHtml(m.group(1)!).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return null;
  }
  out['developer'] = grab([
    RegExp(r'class="maker_name"[^>]*>\s*<a[^>]*>(.*?)</a>', dotAll: true),
    RegExp(r'maker_id/RG\d+[^>]*>(.*?)</a>', dotAll: true),
  ]) ?? '';
  // outline table rows: th may wrap label in spans; labels vary by locale
  String? rowHtml(List<String> labels) {
    for (final m in RegExp(r'<th[^>]*>(.*?)</th>.*?<td[^>]*>(.*?)</td>', dotAll: true).allMatches(html)) {
      final label = _stripHtml(m.group(1)!).replaceAll(RegExp(r'\s+'), '');
      if (labels.contains(label)) return m.group(2);
    }
    return null;
  }
  List<String> rowNames(List<String> labels) {
    final cell = rowHtml(labels);
    if (cell == null) return [];
    final links = RegExp(r'<a[^>]*>(.*?)</a>', dotAll: true)
        .allMatches(cell)
        .map((m) => _stripHtml(m.group(1)!).trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (links.isNotEmpty) return links;
    return _stripHtml(cell)
        .split(RegExp(r'[、,/／]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  out['voiceActors'] = rowNames(['声優', '聲優', '声优', 'CV', '出演', 'キャスト', '配役'])
      .map((e) => e.contains(':') || e.contains('：')
          ? e.split(RegExp(r'[:：]')).last.trim() : e)
      .where((e) => e.isNotEmpty).toList();
  if ((out['voiceActors'] as List).isEmpty) {
    out['voiceActors'] = parseCvNames(_stripHtml(html));
  }
  if (asStr(out['developer']).isEmpty) {
    final devs = rowNames(['サークル名', 'メーカー', '社團', '社团', 'ブランド']);
    if (devs.isNotEmpty) out['developer'] = devs.first;
  }
  final genreCell = rowHtml(['ジャンル', '分類', '分类', '类别']);
  final genreRow = genreCell == null ? null : RegExp('(.*)', dotAll: true).firstMatch(genreCell);
  final tags = <String>[];
  if (genreRow != null) {
    for (final m in RegExp(r'<a[^>]*>(.*?)</a>', dotAll: true).allMatches(genreRow.group(1)!)) {
      final v = _stripHtml(m.group(1)!).trim();
      if (v.isNotEmpty && !tags.contains(v)) tags.add(v);
    }
  }
  out['tags'] = tags.take(12).toList();
  out['description'] = grab([
    RegExp(r'itemprop="description"[^>]*>(.*?)</div>', dotAll: true),
    RegExp(r'class="work_parts_area"[^>]*>(.*?)</div>\s*</div>', dotAll: true),
    RegExp(r'class="[^"]*work_parts[^"]*"[^>]*>([\s\S]*?)</div>\s*(?:</div>|<div class="work_)', dotAll: true),
    RegExp(r'"description"\s*:\s*"((?:[^"\\]|\\.)*)"'),
    RegExp(r'<meta (?:property="og:description"|name="description") content="([^"]*)"'),
    RegExp(r'<meta content="([^"]*)" (?:property="og:description"|name="description")'),
  ]) ?? '';
  out['description'] = (out['description'] as String)
      .replaceAll(r'\n', '\n').replaceAll(r'\/', '/');
  out['description'] = cleanDescription(out['description']);
  return out;
}

/// Parse DLsite product.json (maniax/api/=/product.json?workno=) — the
/// structured API behind the work page. Unlike product/info/ajax it
/// carries creators.voice_by （声优）, genres （标签）, maker_name and intro,
/// so detail fields no longer depend on scraping the HTML page (which
/// silently fails behind age-check/region redirects: ajax fields showed
/// but 社团/声优/标签/简介 stayed empty).
/// CV names from free text: CV：白沢サヤカ / 声優：… patterns (intro/cover text).
List<String> parseCvNames(String text) {
  // cast section (games often list VA only here, no voice_by/asmr-300):
  // ◆キャスト ちえ:小波すず, ナビ娘:古都ことり ◆企画…
  final cast = RegExp(r'(?:キャスト|配役)\s*[:：]?\s*([\s\S]{2,160}?)(?=◆|$)')
      .firstMatch(text);
  if (cast != null) {
    final seg = cast.group(1)!;
    final pairs = RegExp(r'[^:：、,/／\s◆]{1,20}\s*[:：]\s*([^\s、,/／◆（(【]{2,20})')
        .allMatches(seg)
        .map((m) => m.group(1)!.trim())
        .where((e) => e.isNotEmpty && !e.contains('http'))
        .toList();
    if (pairs.isNotEmpty) return pairs;
    final plain = seg.split(RegExp(r'[、,/／\n]'))
        .map((e) => e.trim())
        .where((e) => e.length >= 2 && e.length <= 20)
        .toList();
    if (plain.isNotEmpty) return plain;
  }

  for (final re in [
    RegExp(r'(?:CV|声優|聲優|声优)\s*[:：]\s*([^\n\r<（(【\[|/]{2,40})'),
  ]) {
    final m = re.firstMatch(text);
    if (m != null) {
      var v = m.group(1)!.trim().split(RegExp(r'\s|が|は|の')).first.replaceAll(RegExp(r'[。．]+$'), '');
      if (v.isNotEmpty && !v.contains('http')) {
        return v.split(RegExp(r'[、,/／&＆]')).map((e) => e.trim())
            .where((e) => e.isNotEmpty && e.length <= 20).toList();
      }
    }
  }
  return [];
}

Json parseDlsiteProductJson(dynamic j) {
  final out = <String, dynamic>{
    'developer': '', 'voiceActors': <String>[], 'tags': <String>[],
    'description': '',
  };
  Json it = {};
  if (j is List && j.isNotEmpty) it = asJson(j.first);
  if (j is Map) {
    final m = asJson(j);
    it = m.containsKey('workno') || m.containsKey('work_name')
        ? m
        : (m.values.isNotEmpty ? asJson(m.values.first) : {});
  }
  if (it.isEmpty) return out;
  out['developer'] = asStr(it['maker_name']);
  List<String> names(dynamic v) {
    final r = <String>[];
    void add(String n) {
      n = n.trim();
      if (n.isNotEmpty && !r.contains(n)) r.add(n);
    }
    if (v is String) {
      v.split(RegExp(r'[、,/／]')).forEach(add);
    } else if (v is Map) {
      // {id: name} or {name: ...} shapes
      final m = asJson(v);
      if (m['name'] != null) { add(asStr(m['name'])); }
      else { m.values.forEach((e) => names(e).forEach(add)); }
    } else {
      for (final e in asList(v)) {
        if (e is Map) {
          final m = asJson(e);
          add(asStr(m['name'] ?? m['creator_name'] ?? m['value'] ?? ''));
        } else { add(asStr(e)); }
      }
    }
    return r;
  }
  final creators = asJson(it['creators']);
  var vas = names(creators['voice_by'] ?? creators['voice'] ??
      creators['cv'] ?? it['voice_by'] ?? it['cv']);
  if (vas.isEmpty) {
    vas = parseCvNames(_stripHtml(asStr(it['intro'] ?? it['introductions'] ?? '')));
  }
  out['voiceActors'] = vas;
  out['tags'] = names(it['genres']).take(16).toList();
  var intro = '';
  for (final k in ['intro','introductions','introduction','description',
      'work_intro','work_description','desc','summary','outline']) {
    final v = it[k];
    final t = v is List ? v.map(asStr).join('\n') : asStr(v);
    if (t.trim().isNotEmpty) { intro = t; break; }
  }
  out['description'] = cleanDescription(_stripHtml(intro));
  return out;
}


/// Official DLsite intro for one RJ (product.json -> ajax -> work page).

/// Official Chinese title from DLsite language editions (via asmr-300
/// other_language_editions_in_db, whose titles are DLsite's zh edition
/// names). 简中 rank1 > 繁中 rank2. Returns (title, rank) or ('',9).
/// 有中文自动用中文，没中文保持日文原文，不机翻。
(String, int) officialZhFromEditions(dynamic other) {
  var best = ('', 9);
  for (final e in asList(other)) {
    final m = asJson(e);
    final lang = asStr(m['lang']);
    final rank = (lang.contains('简体') || lang.contains('簡体') || lang == 'CHI_HANS')
        ? 1
        : (lang.contains('繁') || lang == 'CHI_HANT') ? 2 : 9;
    if (rank >= best.$2) continue;
    var t = asStr(m['title']).trim();
    t = t.replaceFirst(RegExp(r'^【(简体中文版|簡体中文版|繁体中文版|繁體中文版|中文版)】\s*'), '');
    // must actually be Chinese: han present, no kana
    if (t.isEmpty || !RegExp(r'[\u4e00-\u9fff]').hasMatch(t) ||
        RegExp(r'[\u3040-\u30ff]').hasMatch(t)) continue;
    best = (t, rank);
  }
  return best;
}

String stripZhEditionPrefix(String t) => t.trim().replaceFirst(
    RegExp(r'^【(简体中文版|簡体中文版|繁体中文版|繁體中文版|中文版)】\s*'), '');

Future<String> fetchOfficialIntro(String code) async {
  final pj = await httpGetJson(
      'https://www.dlsite.com/maniax/api/=/product.json?workno=$code',
      headers: _dlHeaders);
  var d = asStr(parseDlsiteProductJson(pj)['description']);
  if (d.isNotEmpty) return d;
  final aj = await httpGetJson(
      'https://www.dlsite.com/maniax/product/info/ajax?product_id=$code',
      headers: _dlHeaders);
  if (aj is Map) {
    d = asStr(parseDlsiteProductJson(asJson(asJson(aj)[code]))['description']);
    if (d.isNotEmpty) return d;
  }
  final html = await httpGetText(
      'https://www.dlsite.com/maniax/work/=/product_id/$code.html',
      headers: _dlHeaders);
  if (html != null && html.contains('work_outline')) {
    return asStr(parseDlsitePage(html)['description']);
  }
  return '';
}

Future<Json?> fetchDlsiteWork(String code, {bool withPage = true}) async {
  final j = await httpGetJson(
      'https://www.dlsite.com/maniax/product/info/ajax?product_id=$code',
      headers: _dlHeaders);
  if (j is! Map) return null;
  final it = asJson(asJson(j)[code]);
  if (it.isEmpty) return null;
  var img = asStr(it['work_image']);
  if (img.startsWith('//')) img = 'https:$img';
  final reg = asStr(it['regist_date']);
  final r = baseWork('DLsite', code,
      'https://www.dlsite.com/maniax/work/=/product_id/$code.html');
  r.addAll({
    'title': asStr(it['work_name']),
    'coverUrl': img,
    'coverFull': img,
    'developer': asStr(it['maker_name']),
    'tags': asStrList(it['custom_genres']),
    'releaseDate': reg.length >= 10 ? reg.substring(0, 10) : '',
    'nsfw': asInt(it['age_category']) >= 3,
    'score': asDouble(it['rate_average_2dp']),
    'voiceActors': parseDlsiteProductJson(it)['voiceActors'],
    'description': parseDlsiteProductJson(it)['description'],
    'galClass': 'gal',
    '_bonus': 20,
  });
  // Added via the zh edition code directly: its name may already be Chinese.
  final ownZh = stripZhEditionPrefix(asStr(r['title']));
  if (ownZh != asStr(r['title']) &&
      RegExp(r'[\u4e00-\u9fff]').hasMatch(ownZh) &&
      !RegExp(r'[\u3040-\u30ff]').hasMatch(ownZh)) {
    r['titleZh'] = ownZh;
    r['titleZhRank'] = asStr(r['title']).contains('繁') ? 2 : 1;
  }
  if (withPage) {
    // Structured API first （声优/标签/社团/简介）, HTML page only as fallback.
    final pj = await httpGetJson(
        'https://www.dlsite.com/maniax/api/=/product.json?workno=$code',
        headers: _dlHeaders);
    final prod = parseDlsiteProductJson(pj);
    if (asStr(prod['developer']).isNotEmpty) r['developer'] = prod['developer'];
    if (asStrList(prod['voiceActors']).isNotEmpty) {
      r['voiceActors'] = prod['voiceActors'];
    }
    if (asStrList(prod['tags']).isNotEmpty) r['tags'] = prod['tags'];
    if (asStr(prod['description']).isNotEmpty) {
      r['description'] = prod['description'];
    }
    if (asStrList(r['voiceActors']).isEmpty || asStrList(r['tags']).isEmpty ||
        asStr(r['description']).isEmpty) {
      final html = await httpGetText(
          'https://www.dlsite.com/maniax/work/=/product_id/$code.html',
          headers: _dlHeaders);
      if (html != null && html.contains('work_outline')) {
        final page = parseDlsitePage(html);
        if (asStr(r['developer']).isEmpty &&
            asStr(page['developer']).isNotEmpty) {
          r['developer'] = page['developer'];
        }
        if (asStrList(r['voiceActors']).isEmpty &&
            asStrList(page['voiceActors']).isNotEmpty) {
          r['voiceActors'] = page['voiceActors'];
        }
        if (asStrList(r['tags']).isEmpty &&
            asStrList(page['tags']).isNotEmpty) {
          r['tags'] = page['tags'];
        }
        if (asStr(r['description']).isEmpty &&
            asStr(page['description']).isNotEmpty) {
          r['description'] = page['description'];
        }
      }
    }
    // asmr-300 only for VA + language edition codes; intro itself always
    // official DLsite: 简中版 > 繁中版 > 日文原文（机翻显示）, no third-party text.
    final ai = await httpGetJson(
        'https://api.asmr-300.com/api/workInfo/$code',
        headers: _dlHeaders);
    if (ai is Map) {
      final m = asJson(ai);
      if (asStrList(r['voiceActors']).isEmpty) {
        final vas = asList(m['vas'])
            .map((e) => e is Map ? asStr(asJson(e)['name']) : asStr(e))
            .where((e) => e.isNotEmpty).toList();
        if (vas.isNotEmpty) r['voiceActors'] = vas;
      }
      final (zhT, zhR) = officialZhFromEditions(m['other_language_editions_in_db']);
      if (zhT.isNotEmpty && zhR < titleZhRankOf(r)) {
        r['titleZh'] = zhT; r['titleZhRank'] = zhR;
      }
      final eds = asList(m['language_editions']).map(asJson).toList();
      String? edCode(String lang) {
        for (final e in eds) {
          if (asStr(e['lang']) == lang) return asStr(e['workno']).toUpperCase();
        }
        return null;
      }
      final curLang = eds
          .where((e) => asStr(e['workno']).toUpperCase() == code)
          .map((e) => asStr(e['lang'])).firstOrNull ?? '';
      final title = asStr(r['title']);
      final isHans = curLang == 'CHI_HANS' || title.contains('简体中文版');
      if (!isHans) {
        for (final lang in ['CHI_HANS', 'CHI_HANT']) {
          final ec = edCode(lang);
          if (ec == null || ec == code || !RegExp(r'^(RJ|VJ|BJ)\d+$').hasMatch(ec)) {
            continue;
          }
          final d = await fetchOfficialIntro(ec)
              .timeout(const Duration(seconds: 12), onTimeout: () => '')
              .catchError((_) => '');
          if (d.isNotEmpty) { r['description'] = d; break; }
          if (lang == 'CHI_HANT') break;
        }
      }
    }
  }
  return r;
}

Future<List<String>> dlsiteKeywordCodes(String kw, {int limit = 12}) async {
  final codes = <String>[];
  // voice/ASMR category first (work_type SOU), then general
  for (final url in [
    'https://www.dlsite.com/maniax/fsr/=/language/jp/sex_category%5B0%5D/male/age_category%5B0%5D/general/age_category%5B1%5D/r15/age_category%5B2%5D/adult/work_type_category%5B0%5D/audio/keyword/${Uri.encodeComponent(kw)}/order/trend',
    'https://www.dlsite.com/maniax/fsr/=/keyword/${Uri.encodeComponent(kw)}',
  ]) {
    final html = await httpGetText(url, headers: _dlHeaders);
    if (html == null) continue;
    for (final m in RegExp(r'product_id/((?:RJ|VJ|BJ)\d+)').allMatches(html)) {
      final code = m.group(1)!;
      if (!codes.contains(code)) codes.add(code);
      if (codes.length >= limit) return codes;
    }
    if (codes.isNotEmpty) break;
  }
  return codes;
}

Future<List<Json>> searchDlsite(String kw, {bool withPage = false, int limit = 12}) async {
  final codes = <String>[];
  for (final m in RegExp(r'\b(RJ|VJ|BJ)\d{6,8}\b', caseSensitive: false).allMatches(kw)) {
    final code = m.group(0)!.toUpperCase();
    if (!codes.contains(code)) codes.add(code);
  }
  final isCode = codes.isNotEmpty;
  if (!isCode) codes.addAll(await dlsiteKeywordCodes(kw, limit: limit));
  final works = await Future.wait(codes.take(limit).map((c) =>
      fetchDlsiteWork(c, withPage: isCode || withPage).timeout(const Duration(seconds: 10),
          onTimeout: () => null).catchError((_) => null)));
  return works.whereType<Json>().toList();
}

Future<List<Json>> searchStub(String kw) async => [];

Future<List<Json>> runSearch(String kw, Json settings, String serverBase) async {
  final nsfwOn = asBool(settings['nsfw']);
  var all = await searchDlsite(kw)
      .timeout(const Duration(seconds: 15), onTimeout: () => <Json>[])
      .catchError((_) => <Json>[]);
  if (!nsfwOn) all = all.where((r) => !asBool(r['nsfw'])).toList();
  final isCode = RegExp(r'\b(RJ|VJ|BJ)\d{6,8}\b', caseSensitive: false).hasMatch(kw);
  for (final r in all) {
    r['_ts'] = titleScore(kw, r);
  }
  if (!isCode) {
    // keyword results come from DLsite relevance order; keep title/VA/maker hits
    all = all.where((r) =>
        asInt(r['_ts']) >= 30 ||
        asStr(r['developer']).contains(kw) ||
        asStrList(r['voiceActors']).any((v) => v.contains(kw)) ||
        asStrList(r['tags']).any((v) => v.contains(kw))).toList();
  }
  final merged = filterBlocked(mergeResults(all));
  merged.sort((a, b) => asInt(b['_ts']).compareTo(asInt(a['_ts'])));
  return merged.take(30).toList();
}

// ---------- developer / tag pages ----------

Future<({List<Json> works, String original})> fetchVndbDeveloper(String name) async {
  final codes = await dlsiteKeywordCodes(name, limit: 24);
  final works = await Future.wait(codes.map((c) =>
      fetchDlsiteWork(c, withPage: false).timeout(const Duration(seconds: 10),
          onTimeout: () => null).catchError((_) => null)));
  return (works: filterBlocked(works.whereType<Json>().toList()), original: '');
}

Future<List<Json>> fetchBangumiDeveloper(String name) async {
  final j = await httpGetJson(
      'https://api.bgm.tv/search/subject/${Uri.encodeComponent(name)}?type=4&responseGroup=large');
  if (j is! Map) throw Exception('bangumi');
  return asList(j['list']).map(asJson).where((x) => asInt(x['type']) == 4).map((x) {
    final images = asJson(x['images']);
    var cover = asStr(images['large']).isNotEmpty ? asStr(images['large']) : asStr(images['common']);
    cover = cover.replaceFirst('http:', 'https:');
    final r = baseWork('Bangumi', asStr(x['id']), 'https://bgm.tv/subject/${asStr(x['id'])}');
    r.addAll({
      'title': asStr(x['name']),
      'titleZh': asStr(x['name_cn']),
      'titleZhRank': asStr(x['name_cn']).isNotEmpty ? 3 : 9,
      'coverUrl': cover,
      'releaseDate': asStr(x['air_date']),
      'developer': name,
      'description': cleanDescription(x['summary']),
      'score': asDouble(asJson(x['rating'])['score']),
    });
    return r;
  }).toList();
}

Future<({List<Json> works, String id})> fetchVndbTag(String name, String id) async {
  if (isBlockedTagName(name)) return (works: <Json>[], id: id);
  final codes = await dlsiteKeywordCodes(name, limit: 24);
  final works = await Future.wait(codes.map((c) =>
      fetchDlsiteWork(c, withPage: false).timeout(const Duration(seconds: 10),
          onTimeout: () => null).catchError((_) => null)));
  return (works: filterBlocked(works.whereType<Json>().toList()), id: id);
}

/// Detail page lazy-loads the (heavy) description only when opened.
Future<String> fetchVndbDescription(String vndbId) async {
  if (!RegExp(r'^v\d+$').hasMatch(vndbId)) return '';
  final j = await httpPostJson('https://api.vndb.org/kana/vn', {
    'filters': ['id', '=', vndbId],
    'fields': 'description',
    'results': 1,
  });
  if (j is! Map) return '';
  final list = asList(j['results']);
  if (list.isEmpty) return '';
  return cleanDescription(asJson(list.first)['description']);
}

// ---------- translation ----------

Future<String?> translateChunk(String text, String tl) async {
  final g = await httpGetJson(
      'https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$tl&dt=t&q=${Uri.encodeComponent(text)}');
  if (g is List && g.isNotEmpty && g[0] is List) {
    final out = (g[0] as List)
        .map((seg) => seg is List && seg.isNotEmpty ? asStr(seg[0]) : '')
        .join();
    if (!isBadTranslation(out)) return out;
  }
  var src = detectScript(text);
  if (src == 'zh') src = 'zh-CN';
  if (src.isEmpty) src = 'en';
  final m = await httpGetJson(
      'https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(text)}&langpair=$src|$tl');
  if (m is Map) {
    final out = asJson(m['responseData'])['translatedText'];
    final status = m['responseStatus'];
    if ((status == null || asInt(status) == 200) && !isBadTranslation(out)) {
      return out.toString();
    }
  }
  return null;
}

Future<String?> translateText(String text, String tl) async {
  if (!needsTranslation(text, tl)) return text;
  final buf = StringBuffer();
  var i = 0;
  while (i < text.length) {
    var end = i + 1200 < text.length ? i + 1200 : text.length;
    if (end < text.length) {
      final cutN = text.lastIndexOf('\n', end);
      final cutP = text.lastIndexOf('。', end);
      final cut = cutN > cutP ? cutN : cutP;
      if (cut > i + 200) end = cut + 1;
    }
    final tr = await translateChunk(text.substring(i, end), tl);
    if (isBadTranslation(tr)) return null;
    buf.write(tr);
    i = end;
  }
  final out = buf.toString();
  return isBadTranslation(out) ? null : out;
}

Future<List<String>> translateTags(List<String> tags, String tl) async {
  if (!tags.any((x) => needsTranslation(x, tl))) return tags;
  final tr = await translateChunk(tags.join('\n'), tl);
  if (!isBadTranslation(tr)) {
    final parts = tr!.split('\n');
    if (parts.length == tags.length) {
      return [
        for (var i = 0; i < tags.length; i++)
          isBadTranslation(parts[i]) ? tags[i] : parts[i].trim()
      ];
    }
  }
  final out = <String>[];
  for (final x in tags) {
    if (needsTranslation(x, tl)) {
      final one = await translateChunk(x, tl);
      out.add(!isBadTranslation(one) ? one!.trim() : x);
    } else {
      out.add(x);
    }
  }
  return out;
}

// ---------- buy links ----------

String srcIdOf(Json r, List<String> names) {
  final pools = [asJson(r['externalIds']), asJson(r['sourceIds'])];
  for (final pool in pools) {
    for (final e in pool.entries) {
      if (names.any((n) => n.toLowerCase() == e.key.toLowerCase()) &&
          asStr(e.value).isNotEmpty) return asStr(e.value);
    }
  }
  final want = names.map((n) => n.toLowerCase()).toSet();
  final source = asStr(r['source']).toLowerCase();
  final srcs = asStrList(r['sources']).map((e) => e.toLowerCase()).toSet();
  if (want.contains(source) || srcs.intersection(want).isNotEmpty) {
    final v = asStr(r['externalId']);
    if (v.isNotEmpty) return v;
  }
  // parse from externalUrl / record id (native/web synced shapes)
  final url = '${asStr(r['externalUrl'])} ${asStr(r['id'])}';
  if (want.contains('vndb')) {
    final m = RegExp(r'vndb\.org/(v\d+)').firstMatch(url) ??
        RegExp(r'^(v\d+)$').firstMatch(asStr(r['id']));
    if (m != null) return m.group(1)!;
  }
  if (want.contains('bangumi')) {
    final m = RegExp(r'(?:bgm\.tv|bangumi\.tv)/subject/(\d+)').firstMatch(url);
    if (m != null) return m.group(1)!;
  }
  return '';
}

/// Returns (buy links, info links) as [label, url] pairs. Search jumps only,
/// never guessed product URLs (except real RJ/appid/subject ids).
(List<List<String>>, List<List<String>>) buyLinks(Json r, String searchLabel, String infoLabel) {
  final title = asStr(r['title']).isNotEmpty ? asStr(r['title']) : asStr(r['titleZh']);
  final enc = Uri.encodeComponent(title);
  final ext = asStr(r['externalUrl']);
  final buy = <List<String>>[];
  final info = <List<String>>[];
  final seen = <String>{};
  void add(List<List<String>> list, String label, String url) {
    if (url.isNotEmpty && seen.add(url)) list.add([label, url]);
  }

  final rjMatch = RegExp(r'\b(RJ|VJ|BJ)\d{6,8}\b', caseSensitive: false)
      .firstMatch('${srcIdOf(r, ['DLsite', 'dlsite'])} $ext');
  if (rjMatch != null) {
    final code = rjMatch.group(0)!.toUpperCase();
    add(buy, 'DLsite · $code', 'https://www.dlsite.com/maniax/work/=/product_id/$code.html');
  } else {
    add(buy, 'DLsite · $searchLabel', 'https://www.dlsite.com/maniax/fsr/=/keyword/$enc');
  }
  return (buy, info);
}
