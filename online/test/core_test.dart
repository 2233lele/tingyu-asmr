import 'package:flutter_test/flutter_test.dart';
import 'package:asmr_tracker/core.dart';

void main() {
  test('officialZhFromEditions 简中优先去前缀，日文不算中文', () {
    final (t, r) = officialZhFromEditions([
      {'lang': '繁體中文', 'title': '【繁體中文版】繁體名'},
      {'lang': '简体中文', 'title': '【简体中文版】【全篇舌吻特化】被遗弃的猫咪小雪'},
      {'lang': '日本語', 'title': '捨て猫ユキ'},
    ]);
    expect(r, 1);
    expect(t, '【全篇舌吻特化】被遗弃的猫咪小雪');
    expect(officialZhFromEditions([{'lang':'简体中文','title':'【簡体中文版】捨て猫ユキ'}]).$1, '');
  });
  test('statuses are listening statuses', () {
    expect(kStatuses, ['想听', '在听', '已听完', '搁置', '弃坑']);
    expect(kSources.length, 1);
    expect(kSources.first[1], 'DLsite');
  });
  test('parseDlsitePage extracts circle/VA/tags/desc', () {
    const html = '''
<div class="maker_name"><a href="/maniax/circle/profile/=/maker_id/RG1.html">テスト社团</a></div>
<table id="work_outline">
<tr><th>声優</th><td>声優A、声優B</td></tr>
<tr><th>ジャンル</th><td><a>耳かき</a><a>ASMR</a></td></tr>
</table>
<div itemprop="description">あらすじ<br>二行目</div>''';
    final p = parseDlsitePage(html);
    expect(p['developer'], 'テスト社团');
    expect(asStrList(p['voiceActors']), ['声優A', '声優B']);
    const html2 = '<table id="work_outline"><tr><th><span>聲優</span></th>'
        '<td><a href="/fsr/=/keyword/x">陽向葵ゅか</a> / <a>涼花みなせ</a></td></tr>'
        '<tr><th>サークル名</th><td><a>社团X</a></td></tr></table>';
    final p2 = parseDlsitePage(html2);
    expect(asStrList(p2['voiceActors']), ['陽向葵ゅか', '涼花みなせ']);
    expect(p2['developer'], '社团X');
    expect(asStrList(p['tags']), ['耳かき', 'ASMR']);
    expect(asStr(p['description']), contains('あらすじ'));
  });
  test('parseCvNames cast section RJ393720 game VA', () {
    expect(
        parseCvNames('◆原画 K子 ◆キャスト ちえ:小波すず, ナビ娘:古都ことり ◆企画 ちゃた'),
        ['小波すず', '古都ことり']);
    final p = parseDlsitePage(
        '<table><tr><th>キャスト</th><td>ちえ:小波すず、ナビ娘:古都ことり</td></tr></table>');
    expect(asStrList(p['voiceActors']), ['小波すず', '古都ことり']);
  });
  test('BL blocked, otokonoko kept', () {
    expect(isBlockedWork({'tags': ['Yaoi']}), true);
    expect(isBlockedWork({'tags': ['男の娘']}), false);
    expect(isBlockedWork({'tags': ['Male on Trap']}), false);
  });
  test('buyLinks DLsite only with RJ direct', () {
    final (buy, info) = buyLinks({
      'title': 'x',
      'externalIds': {'dlsite': 'RJ01064816'},
      'externalUrl': 'https://www.dlsite.com/maniax/work/=/product_id/RJ01064816.html',
    }, '搜索', '资料');
    expect(buy.length, 1);
    expect(buy.first[1], contains('RJ01064816'));
    expect(info, isEmpty);
  });
  test('mergeData newer wins + tombstone + categories union', () {
    final a = emptyData();
    a['records'] = [
      {'id': 'r1', 'title': 'A', 'status': '想听', 'tags': ['x'], 'updatedAt': 100},
      {'id': 'r2', 'title': 'B', 'tags': [], 'tagsMeta': [], 'tagIds': {}, 'updatedAt': 100},
    ];
    a['categories'] = ['猫娘'];
    a['updatedAt'] = 100;
    final b = emptyData();
    b['records'] = [
      {'id': 'r1', 'title': 'A', 'status': '已听完', 'tags': ['y'], 'updatedAt': 200},
    ];
    b['categories'] = ['巫女'];
    b['tombstones'] = {'r2': 300};
    b['updatedAt'] = 200;
    final m = mergeData(a, b);
    final recs = recordsOf(m);
    expect(recs.length, 1);
    expect(recs.first['status'], '已听完');
    expect(asStrList(recs.first['tags']), containsAll(['x', 'y']));
    expect(asStrList(m['categories']), containsAll(['猫娘', '巫女']));
  });
  test('titleZh MT rank sanitized, official kept', () {
    final mt = {'titleZh': '机翻名', 'titleZhRank': 4};
    expect(sanitizeTitleZh(mt), true);
    expect(mt['titleZh'], '');
    final ok = {'titleZh': '官方名', 'titleZhRank': 1};
    expect(sanitizeTitleZh(ok), false);
    expect(ok['titleZh'], '官方名');
  });
  test('tag dictionary official first', () {
    expect(kTagZh['High School'], '高中');
  });
  test('bad translation guard', () {
    expect(isBadTranslation('MYMEMORY WARNING: YOU USED ALL'), true);
    expect(isBadTranslation('正常译文'), false);
  });
  test('settings normalize + serialize round trip', () {
    final data = emptyData();
    data['settings'] = {'theme': 'dark', 'nsfw': true};
    final out = serializeData(data, 'zh-CN');
    final back = normalizeSettings(out['settings']);
    expect(back['theme'], 'dark');
    expect(back['nsfw'], true);
  });

  test('parseDlsiteProductJson RJ01681251 fixture VA/tags', () {
    // Fixture shaped like maniax/api/=/product.json for the screenshot work
    // 【繁体中文版】孕ませ希望…リシスター (RJ01681251, VA 兎月りりむ。).
    final p = parseDlsiteProductJson([
      {
        'workno': 'RJ01681251',
        'work_name': '【繁体中文版】【無料公開中→Live2D動画♡】孕ませ希望♡専属■リシスターと密着ローション懺悔室',
        'maker_name': 'リリムワークス/兎月りりむ。',
        'creators': {
          'voice_by': [
            {'name': '兎月りりむ。'}
          ]
        },
        'genres': [
          {'name': 'ASMR', 'id': 497},
          {'name': 'バイノーラル/ダミヘ'},
          {'name': 'シスター'},
          {'name': 'ささやき'},
          {'name': '妊娠/孕ませ'},
          {'name': '耳舐め'},
        ],
        'intro': 'あらすじ<br>二行目',
      }
    ]);
    expect(p['developer'], 'リリムワークス/兎月りりむ。');
    expect(asStrList(p['voiceActors']), ['兎月りりむ。']);
    expect(asStrList(p['tags']),
        ['ASMR', 'バイノーラル/ダミヘ', 'シスター', 'ささやき', '妊娠/孕ませ', '耳舐め']);
    expect(asStr(p['description']), contains('あらすじ'));
    expect(kTagZh['耳舐め'], '舔耳');
    expect(kTagZh['シスター'], '修女');
    // empty / region-blocked shapes stay empty, no crash
    expect(asStrList(parseDlsiteProductJson([])['voiceActors']), isEmpty);
    expect(asStrList(parseDlsiteProductJson(null)['tags']), isEmpty);
    // RJ01067908 耳かきリフレ『春乃撫子』Whisp, CV 白沢サヤカ:
    // creators.voice_by as id->name map / intro CV fallback shapes
    final w = parseDlsiteProductJson([{
      'workno': 'RJ01067908', 'maker_name': 'Whisp',
      'creators': {'voice_by': {'12345': '白沢サヤカ'}},
      'genres': [{'name': 'ASMR'}], 'intro': 'CV：白沢サヤカ',
    }]);
    expect(asStrList(w['voiceActors']), ['白沢サヤカ']);
    final w2 = parseDlsiteProductJson([{
      'workno': 'RJ01067908', 'maker_name': 'Whisp',
      'creators': {}, 'genres': [{'name': 'ASMR'}],
      'intro': '新人キャスト CV:白沢サヤカ が担当',
    }]);
    expect(asStrList(w2['voiceActors']), ['白沢サヤカ']);
    // intro under alternate field names / list shape (简介为空修复)
    expect(asStr(parseDlsiteProductJson([{'workno':'RJ1','description':'説明文'}])['description']), '説明文');
    expect(asStr(parseDlsiteProductJson([{'workno':'RJ1','introductions':['一行','二行']}])['description']), contains('二行'));
    expect(asStr(parseDlsitePage('<meta property="og:description" content="あらすじOG">')['description']), 'あらすじOG');
  });

  test('syncContentHash ignores updatedAt/order, catches real changes', () {
    final a = emptyData();
    a['records'] = [
      {'id': 'r2', 'title': 'B', 'tags': [], 'tagsMeta': [], 'tagIds': {}, 'updatedAt': 100},
      {'id': 'r1', 'title': 'A', 'tags': ['x'], 'tagsMeta': [{'id': '', 'name': 'x', 'category': ''}], 'tagIds': {}, 'updatedAt': 100},
    ];
    a['categories'] = ['巫女', '猫娘'];
    a['updatedAt'] = 100;
    final b = emptyData();
    b['records'] = [
      {'updatedAt': 100, 'tags': ['x'], 'tagsMeta': [{'name': 'x', 'category': '', 'id': ''}], 'tagIds': {}, 'title': 'A', 'id': 'r1'},
      {'id': 'r2', 'title': 'B', 'tags': [], 'tagsMeta': [], 'tagIds': {}, 'updatedAt': 100},
    ];
    b['categories'] = ['猫娘', '巫女'];
    b['updatedAt'] = 999999; // newer pack, same content -> no PUT needed
    expect(syncContentHash(a, 'zh-CN'), syncContentHash(b, 'zh-CN'));
    // merged-with-remote equals remote when nothing local is new
    final m = mergeData(a, b);
    expect(syncContentHash(m, 'zh-CN'), syncContentHash(b, 'zh-CN'));
    b['records'][0]['title'] = 'A2';
    expect(syncContentHash(a, 'zh-CN') == syncContentHash(b, 'zh-CN'), false);
  });
}
