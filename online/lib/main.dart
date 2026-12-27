// 樱册 SakuraLog 4.0 — full Flutter migration of native 3.2.
// Flat, no shadows, built-in Noto Sans SC, pink accent sparingly.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'i18n.dart';

void main() => runApp(const AsmrApp());

const _pink = Color(0xFFC98AA6);
const _green = Color(0xFF34C759);
const _red = Color(0xFFD64545);
const _channel = MethodChannel('asmr/native');

class Pal {
  final bool dark;
  const Pal(this.dark);
  Color get bg => dark ? const Color(0xFF171512) : const Color(0xFFFAF7F2);
  Color get card => dark ? const Color(0xFF211E1A) : Colors.white;
  Color get ink => dark ? const Color(0xFFF3EFE8) : const Color(0xFF2B2620);
  Color get grey => dark ? const Color(0xFFB3AA9E) : const Color(0xFF8A8175);
  Color get faint => dark ? const Color(0xFF8B8276) : const Color(0xFFB0A696);
  Color get line => dark ? const Color(0xFF332E28) : const Color(0xFFEBE3D8);
  Color get chip => dark ? const Color(0xFF2A2621) : const Color(0xFFF3EDE4);
  Color get coverBg => dark ? const Color(0xFF2A2621) : const Color(0xFFF0E9DE);
}

const _extraI18n = <String, Map<String, String>>{
  'zh-CN': {
    'autoSync': '自动同步', 'autoSyncDesc': '改动后自动上传，打开时自动获取',
    'changePw': '改密码', 'oldPw': '旧密码', 'newPw': '新密码（至少 12 位）',
    'confirmPw': '确认新密码', 'pwChanged': '密码已修改', 'pwMismatch': '两次新密码不一致',
    'pwTooShort': '新密码至少 12 位', 'save': '保存', 'cancel': '取消',
    'rename': '改名', 'delete': '删除', 'lastSync': '上次同步', 'never': '从未',
    'syncing': '同步中…', 'openFail': '打不开链接，已复制', 'copied': '链接已复制',
    'previewAdd': '加入我的库', 'developer': '社团', 'voiceActor': '声优', 'trial': '试听', 'tags': '标签',
    'description': '简介', 'originalTitle': '原名', 'source': '来源', 'retry': '重试',
  },
  'zh-TW': {
    'autoSync': '自動同步', 'autoSyncDesc': '變更後自動上傳，開啟時自動取得',
    'changePw': '改密碼', 'oldPw': '舊密碼', 'newPw': '新密碼（至少 12 位）',
    'confirmPw': '確認新密碼', 'pwChanged': '密碼已修改', 'pwMismatch': '兩次新密碼不一致',
    'pwTooShort': '新密碼至少 12 位', 'save': '儲存', 'cancel': '取消',
    'rename': '改名', 'delete': '刪除', 'lastSync': '上次同步', 'never': '從未',
    'syncing': '同步中…', 'openFail': '打不開連結，已複製', 'copied': '連結已複製',
    'previewAdd': '加入我的庫', 'developer': '社團', 'voiceActor': '聲優', 'trial': '試聽', 'tags': '標籤',
    'description': '簡介', 'originalTitle': '原名', 'source': '來源', 'retry': '重試',
  },
  'ja': {
    'autoSync': '自動同期', 'autoSyncDesc': '変更は自動でアップロード、起動時に自動取得',
    'changePw': 'パスワード変更', 'oldPw': '現在のパスワード',
    'newPw': '新しいパスワード（12文字以上）', 'confirmPw': '新しいパスワード（確認）',
    'pwChanged': 'パスワードを変更しました', 'pwMismatch': '新しいパスワードが一致しません',
    'pwTooShort': '12文字以上にしてください', 'save': '保存', 'cancel': 'キャンセル',
    'rename': '名前を変更', 'delete': '削除', 'lastSync': '前回の同期', 'never': 'なし',
    'syncing': '同期中…', 'openFail': 'リンクを開けませんでした。コピーしました',
    'copied': 'リンクをコピーしました', 'previewAdd': 'ライブラリに追加',
    'developer': 'サークル', 'voiceActor': '声優', 'trial': '試聴', 'tags': 'タグ', 'description': 'あらすじ',
    'originalTitle': '原題', 'source': '出典', 'retry': '再試行',
  },
  'en': {
    'autoSync': 'Auto sync', 'autoSyncDesc': 'Changes upload automatically, pulls on open',
    'changePw': 'Change password', 'oldPw': 'Current password',
    'newPw': 'New password (12+ chars)', 'confirmPw': 'Confirm new password',
    'pwChanged': 'Password changed', 'pwMismatch': 'New passwords do not match',
    'pwTooShort': 'Use at least 12 characters', 'save': 'Save', 'cancel': 'Cancel',
    'rename': 'Rename', 'delete': 'Delete', 'lastSync': 'Last sync', 'never': 'Never',
    'syncing': 'Syncing…', 'openFail': 'Could not open link — copied instead',
    'copied': 'Link copied', 'previewAdd': 'Add to my library',
    'developer': 'Circle', 'voiceActor': 'Voice actor', 'trial': 'Listen', 'tags': 'Tags', 'description': 'Synopsis',
    'originalTitle': 'Original title', 'source': 'Source', 'retry': 'Retry',
  },
};

String normalizeServer(String v) {
  var u = v.trim().replaceAll(RegExp(r'\s+'), '');
  u = u.replaceAll(RegExp(r'/+$'), '');
  // Tolerate pasting the full API URL instead of just the host.
  u = u.replaceAll(RegExp(r'/api/(asmr-data|data|password)$'), '');
  u = u.replaceAll(RegExp(r'/+$'), '');
  if (u.isEmpty) return u;
  if (u.startsWith('//')) u = 'https:$u';
  else if (!u.contains('://')) u = 'https://$u';
  return u;
}

class Store extends ChangeNotifier with WidgetsBindingObserver {
  Json data = emptyData();
  String langPref = 'system';
  String server = '';
  String password = '';
  bool loaded = false;
  bool syncing = false;
  String lastSyncText = '';
  String lastSyncError = '';
  Directory? _dir;
  Timer? _pushTimer;
  Timer? _pollTimer;
  Timer? _retryTimer;
  bool _foreground = true;
  int _lastRemoteUpdatedAt = -1;
  Map<String, dynamic> transCache = {};
  final Set<String> _transInFlight = {};
  final Set<String> _labelQueue = {};
  Timer? _labelTimer;
  final Set<String> _officialTried = {};
  bool _officialInFlight = false;

  Json get settings => asJson(data['settings']);
  List<Json> get records => recordsOf(data);
  List<String> get categories => asStrList(data['categories']);
  bool get nsfwOn => asBool(settings['nsfw']);
  bool get autoSync => settings['autoSync'] == null || asBool(settings['autoSync']);

  String get lang {
    if (langPref != 'system') return langPref;
    final tag = WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();
    if (tag.startsWith('zh')) {
      return (tag.contains('TW') || tag.contains('HK') || tag.contains('Hant'))
          ? 'zh-TW'
          : 'zh-CN';
    }
    if (tag.startsWith('ja')) return 'ja';
    if (tag.startsWith('en')) return 'en';
    return 'zh-CN';
  }

  String t(String key, [Map<String, Object?> params = const {}]) {
    var s = kI18n[lang]?[key] ?? _extraI18n[lang]?[key] ?? kI18n['zh-CN']?[key] ??
        _extraI18n['zh-CN']?[key] ?? key;
    params.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  String tStatus(String status) {
    const keys = {
      '想听': 'st_want', '在听': 'st_playing', '已听完': 'st_done',
      '搁置': 'st_hold', '弃坑': 'st_dropped',
    };
    final k = keys[status];
    return k == null ? status : t(k);
  }

  Pal pal(BuildContext context) {
    final theme = asStr(settings['theme']);
    final dark = theme == 'dark' ||
        (theme == 'auto' &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    return Pal(dark);
  }

  Future<File?> _file(String name) async {
    if (_dir == null) {
      try {
        final path = await _channel.invokeMethod<String>('docsDir');
        if (path != null) _dir = Directory(path);
      } catch (_) {}
    }
    return _dir == null ? null : File('${_dir!.path}/$name');
  }

  Future<void> load() async {
    try {
      final pf = await _file('asmr_prefs.json');
      if (pf != null && await pf.exists()) {
        final j = asJson(jsonDecode(await pf.readAsString()));
        server = asStr(j['server']).isNotEmpty ? normalizeServer(asStr(j['server'])) : server;
        password = asStr(j['password']);
        langPref = asStr(j['lang']).isNotEmpty ? asStr(j['lang']) : 'system';
        lastSyncText = asStr(j['lastSync']);
      }
      final df = await _file('asmr_data.json');
      if (df != null && await df.exists()) {
        data = mergeData(emptyData(), asJson(jsonDecode(await df.readAsString())));
      }
      final tf = await _file('asmr_trans.json');
      if (tf != null && await tf.exists()) {
        transCache = asJson(jsonDecode(await tf.readAsString()));
        transCache.removeWhere((k, v) {
          final m = asJson(v);
          return (asStr(m['desc']).isNotEmpty && isBadTranslation(m['desc'])) ||
              asStrList(m['tags']).any(isBadTranslation);
        });
      }
    } catch (_) {}
    var purged = false;
    for (final r in records) {
      if (sanitizeTitleZh(r)) purged = true;
      for (final t in [asStr(r['title']), asStr(r['altTitle'])]) {
        if (t.isEmpty) continue;
        final keys = transCache.keys.where((k) => k.startsWith('tag|') && k.endsWith('|$t')).toList();
        for (final k in keys) { transCache.remove(k); purged = true; }
      }
    }
    if (purged) { unawaited(saveLocal()); unawaited(_saveTrans()); }
    data['settings'] = normalizeSettings(data['settings']);
    loaded = true;
    WidgetsBinding.instance.addObserver(this);
    notifyListeners();
    _startPoll();
    unawaited(ensureOfficialNames());
    if (autoSync && password.isNotEmpty) unawaited(syncNow(silent: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && autoSync && password.isNotEmpty) unawaited(_pull());
  }

  Future<void> _savePrefs() async {
    try {
      final pf = await _file('asmr_prefs.json');
      await pf?.writeAsString(jsonEncode({
        'server': server, 'password': password,
        'lang': langPref, 'lastSync': lastSyncText,
      }));
    } catch (_) {}
  }

  Future<void> saveLocal() async {
    try {
      final df = await _file('asmr_data.json');
      await df?.writeAsString(jsonEncode(serializeData(data, langPref)));
    } catch (_) {}
  }

  Future<void> _saveTrans() async {
    try {
      final tf = await _file('asmr_trans.json');
      await tf?.writeAsString(jsonEncode(transCache));
    } catch (_) {}
  }

  void changed() {
    data['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    data['settings'] = normalizeSettings(data['settings']);
    unawaited(saveLocal());
    notifyListeners();
    if (autoSync && password.isNotEmpty) {
      _pushTimer?.cancel();
      _pushTimer =
          Timer(const Duration(seconds: 8), () => unawaited(syncNow(silent: true)));
    }
  }

  void _startPoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_foreground && autoSync && password.isNotEmpty && !syncing) {
        unawaited(_pull());
      }
    });
  }

  String get _base => normalizeServer(server);
  Map<String, String> get _authHeaders => {
        'X-Sync-Password': password.trim(),
        'X-GalLog-Password': password.trim(),
        'Authorization': 'Bearer ${password.trim()}',
        'Accept': 'application/json',
      };

  Future<void> _pull() async {
    final (status, body) = await httpRaw('GET', '$_base/api/asmr-data', headers: _authHeaders);
    if (status != 200) return;
    try {
      final remote = asJson(jsonDecode(body));
      final remoteAt = asInt(remote['updatedAt']);
      if (remoteAt == _lastRemoteUpdatedAt) return;
      _lastRemoteUpdatedAt = remoteAt;
      final before = jsonEncode(serializeData(data, langPref));
      data = mergeData(data, remote);
      if (before != jsonEncode(serializeData(data, langPref))) {
        await saveLocal();
        notifyListeners();
        unawaited(ensureOfficialNames());
      }
    } catch (_) {}
  }

  Future<String?> syncNow({bool silent = false}) async {
    if (password.isEmpty) return 'wrongPw';
    if (syncing) return null;
    syncing = true;
    notifyListeners();
    try {
      final (status, body) = await httpRaw('GET', '$_base/api/asmr-data', headers: _authHeaders);
      if (status == 401) return 'wrongPw';
      if (status != 200) { lastSyncError = 'HTTP $status'; throw Exception('http $status'); }
      final remote = asJson(jsonDecode(body));
      data = mergeData(data, remote);
      // Only write when content actually changed vs the server copy;
      // an unconditional PUT per sync burned the KV free write quota.
      if (syncContentHash(data, langPref) != syncContentHash(remote, langPref)) {
        data['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
        final (putStatus, _) = await httpRaw('PUT', '$_base/api/asmr-data',
            body: jsonEncode(serializeData(data, langPref)), headers: _authHeaders);
        if (putStatus == 401) return 'wrongPw';
        if (putStatus != 200) { lastSyncError = 'HTTP $putStatus'; throw Exception('http $putStatus'); }
      }
      _lastRemoteUpdatedAt = asInt(data['updatedAt']);
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      lastSyncText =
          '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
      await saveLocal();
      await _savePrefs();
      unawaited(refreshStaleDlsite());
      _retryTimer?.cancel();
      lastSyncError = '';
      return null;
    } catch (e) {
      if (lastSyncError.isEmpty) lastSyncError = e.toString();
      if (autoSync) {
        _retryTimer?.cancel();
        _retryTimer =
            Timer(const Duration(seconds: 180), () => unawaited(syncNow(silent: true)));
      }
      return 'syncFail';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<String?> changePassword(String current, String next) async {
    final (status, _) = await httpRaw('POST', '$_base/api/password',
        body: jsonEncode({'currentPassword': current, 'newPassword': next}),
        headers: {
          'X-Sync-Password': current.trim(),
          'X-GalLog-Password': current.trim(),
          'Authorization': 'Bearer ${current.trim()}',
          'Accept': 'application/json',
        });
    if (status == 200) {
      password = next;
      await _savePrefs();
      notifyListeners();
      return null;
    }
    if (status == 401) return 'wrongPw';
    if (status == 400) return 'pwTooShort';
    return 'syncFail';
  }

  void setServerPassword(String srv, String pw) {
    server = srv.trim().isEmpty ? server : normalizeServer(srv);
    password = pw;
    unawaited(_savePrefs());
    notifyListeners();
  }

  void setLang(String v) {
    langPref = v;
    unawaited(_savePrefs());
    changed();
  }

  Json? recordById(String id) {
    for (final r in records) {
      if (asStr(r['id']) == id) return r;
    }
    return null;
  }

  Json? libRecordFor(Json w) {
    final ids = asJson(w['externalIds']);
    for (final r in records) {
      final pools = [asJson(r['externalIds']), asJson(r['sourceIds'])];
      for (final e in ids.entries) {
        if (asStr(e.value).isEmpty) continue;
        if (pools.any((p) =>
            asStr(p[e.key]) == asStr(e.value) ||
            asStr(p[sourceName(e.key)]) == asStr(e.value))) {
          return r;
        }
        if (asStr(r['source']).toLowerCase() == e.key &&
            asStr(r['externalId']) == asStr(e.value)) {
          return r;
        }
      }
      if (sameWork(r, w)) return r;
    }
    return null;
  }

  Json? addWork(Json w) {
    if (libRecordFor(w) != null) return null;
    final ids = asJson(w['externalIds']);
    final srcKey = ids.isEmpty ? 'manual' : ids.keys.first;
    final now = DateTime.now().millisecondsSinceEpoch;
    final r = <String, dynamic>{
      'id': 'r$now${Random().nextInt(99999)}',
      'title': asStr(w['title']),
      'titleZh': asStr(w['titleZh']),
      'titleZhRank': titleZhRankOf(w),
      'altTitle': asStr(w['altTitle']),
      'coverUrl': asStr(w['coverUrl']),
      'developer': asStr(w['developer']),
      'voiceActors': asStrList(w['voiceActors']),
      'coverFull': asStr(w['coverFull']),
      'releaseDate': asStr(w['releaseDate']),
      'tags': asStrList(w['tags']),
      'tagsMeta': w['tagsMeta'] ?? [],
      'description': asStr(w['description']),
      'nsfw': asBool(w['nsfw']),
      'source': srcKey,
      'externalId': asStr(ids[srcKey]),
      'externalIds': ids,
      'sourceIds': {for (final e in ids.entries) sourceName(e.key): e.value},
      'externalUrl': asStr(w['externalUrl']),
      'sources': asStrList(w['sources']),
      'status': '想听',
      'rating': 0,
      'favorite': false,
      'categories': <String>[],
      'playtimeHours': 0,
      'startDate': '',
      'finishDate': '',
      'route': '',
      'review': '',
      'createdAt': now,
      'updatedAt': now,
    };
    syncTagFields(r);
    data['records'] = [r, ...records];
    changed();
    return r;
  }

  void updateRecord(String id, void Function(Json r) mutate) {
    final list = records;
    for (final r in list) {
      if (asStr(r['id']) == id) {
        mutate(r);
        r['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
        syncTagFields(r);
      }
    }
    data['records'] = list;
    changed();
  }

  /// RJ/DLsite 信息变更自动同步：re-check ajax+作品页，更新标题/封面/
  /// 声优/社团/标签/简介，保留状态/评分/短评/收藏/分类。旧 RJ 失效时
  /// 按原标题搜索找新 RJ 并更新 externalId。
  Future<void> refreshFromDlsite(Json rec, {bool force = false}) async {
    var code = asStr(rec['externalId']).toUpperCase();
    if (!RegExp(r'^(RJ|VJ|BJ)\d{6,8}$').hasMatch(code)) {
      final hay = '${asJson(rec['externalIds'])['dlsite']} ${rec['externalUrl']}';
      code = RegExp(r'(RJ|VJ|BJ)\d{6,8}', caseSensitive: false)
              .firstMatch(hay)?.group(0)?.toUpperCase() ?? '';
    }
    if (!RegExp(r'^(RJ|VJ|BJ)\d{6,8}$').hasMatch(code)) return;
    // missing 声优/社团 -> always refetch, ignore the 24h gate
    if (asStrList(rec['voiceActors']).isEmpty ||
        asStrList(rec['tags']).isEmpty ||
        asStr(rec['developer']).isEmpty ||
        asStr(rec['description']).trim().isEmpty ||
        titleZhRankOf(rec) > 2) force = true;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - asInt(rec['dlCheckedAt']) < 24 * 3600 * 1000) return;
    var fresh = await fetchDlsiteWork(code, withPage: true)
        .timeout(const Duration(seconds: 15), onTimeout: () => null)
        .catchError((_) => null);
    if (fresh == null && asStr(rec['title']).isNotEmpty) {
      final found = await searchDlsite(asStr(rec['title']), withPage: true, limit: 6)
          .timeout(const Duration(seconds: 20), onTimeout: () => <Json>[])
          .catchError((_) => <Json>[]);
      for (final f in found) {
        if (asStr(f['developer']) == asStr(rec['developer']) ||
            asStrList(f['voiceActors']).any(asStrList(rec['voiceActors']).contains)) {
          fresh = f; break;
        }
      }
      fresh ??= found.isNotEmpty ? found.first : null;
    }
    if (fresh == null) return;
    final f = fresh;
    updateRecord(asStr(rec['id']), (x) {
      for (final k in ['title','titleZh','titleZhRank','coverUrl','coverFull','developer','voiceActors',
          'tags','description','releaseDate','nsfw','score','externalId','externalUrl']) {
        final v = f[k];
        if (v == null) continue;
        if (v is String && v.isEmpty) continue;
        if (v is List && v.isEmpty) continue;
        if ((k == 'titleZh' || k == 'titleZhRank') &&
            titleZhRankOf(f) >= titleZhRankOf(x)) continue;
        x[k] = v;
      }
      final ids = asJson(x['externalIds']); ids['dlsite'] = f['externalId'];
      x['externalIds'] = ids;
      x['dlCheckedAt'] = now;
    });
  }

  Future<void> refreshStaleDlsite() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final stale = records.where((r) =>
        RegExp(r'^(RJ|VJ|BJ)\d{6,8}$').hasMatch(asStr(r['externalId']).toUpperCase()) &&
        now - asInt(r['dlCheckedAt']) >= 24 * 3600 * 1000).take(5).toList();
    for (final r in stale) { await refreshFromDlsite(r); }
  }

  void deleteRecord(String id) {
    final tomb = asJson(data['tombstones']);
    tomb[id] = DateTime.now().millisecondsSinceEpoch;
    data['tombstones'] = tomb;
    data['records'] = records.where((r) => asStr(r['id']) != id).toList();
    changed();
  }

  String _transKey(Json r) =>
      '${asStr(r['id']).isNotEmpty ? asStr(r['id']) : '${asStr(r['source'])}:${asStr(r['title'])}'}|$lang';

  Json? cachedTrans(Json r) => null; // 详情：有中文用中文，没有用日语原文，不机翻

  bool detailNeedsTrans(Json r) => false;

  String tagLabel(String name) => textLabel(name);

  /// 标签：中文词典有就中文，没有保持原文（日语），不机翻。
  String textLabel(String name) {
    if (lang.startsWith('zh') && kTagZh.containsKey(name)) return kTagZh[name]!;
    return name;
  }

  /// Backfill official Chinese titles for library records that lack one
  /// (added before official-name support / via VNDB only). Original title
  /// stays in `title` for the subtitle. Runs once per record per session.
  Future<void> ensureOfficialNames({bool force = false}) async {}

  /// 标题禁止机翻：官方简中>官方繁中>民间汉化（titleZh rank1-3），
  /// 没有中文名就显示原名。
  String workTitle(Json w) {
    sanitizeTitleZh(w);
    final zh = asStr(w['titleZh']);
    if (lang.startsWith('zh') && zh.isNotEmpty) return zh;
    return asStr(w['title']).isNotEmpty ? asStr(w['title']) : zh;
  }

  // 社团名不机翻：有中文名字段里就是中文，没有保持原文。
  String devLabel(String dev) => dev.trim();

  Future<void> ensureTagTranslations(List<String> names) async {
    final todo = names
        .where((n) =>
            n.isNotEmpty &&
            needsTranslation(n, lang) &&
            transCache['tag|$lang|$n'] == null &&
            !_transInFlight.contains('tag|$lang|$n'))
        .toSet()
        .toList();
    if (todo.isEmpty) return;
    for (final n in todo) {
      _transInFlight.add('tag|$lang|$n');
    }
    try {
      // chunk to keep each request small
      var changedAny = false;
      for (var i = 0; i < todo.length; i += 20) {
        final chunk = todo.sublist(i, i + 20 > todo.length ? todo.length : i + 20);
        final out = await translateTags(chunk, lang);
        for (var j = 0; j < chunk.length; j++) {
          if (out[j] != chunk[j] && !isBadTranslation(out[j])) {
            transCache['tag|$lang|${chunk[j]}'] = out[j];
            changedAny = true;
          }
        }
      }
      if (changedAny) {
        while (transCache.length > 600) {
          transCache.remove(transCache.keys.first);
        }
        await _saveTrans();
        notifyListeners();
      }
    } catch (_) {
    } finally {
      for (final n in todo) {
        _transInFlight.remove('tag|$lang|$n');
      }
    }
  }

  Future<void> ensureTranslation(Json r) async {
    final key = _transKey(r);
    if (transCache.containsKey(key) || _transInFlight.contains(key)) return;
    _transInFlight.add(key);
    try {
      final origDesc = cleanDescription(r['description']);
      final rawDesc =
          needsTranslation(origDesc, lang) ? await translateText(origDesc, lang) : origDesc;
      final desc = isBadTranslation(rawDesc) ? '' : cleanDescription(rawDesc);
      final tags = await translateTags(asStrList(r['tags']), lang);
      final origTags = asStrList(r['tags']);
      for (var i = 0; i < origTags.length && i < tags.length; i++) {
        if (tags[i] != origTags[i] && !isBadTranslation(tags[i])) {
          transCache['tag|$lang|${origTags[i]}'] = tags[i];
        }
      }
      final descOk = desc.isNotEmpty && desc != origDesc;
      final tagsOk = jsonEncode(tags) != jsonEncode(asStrList(r['tags'])) &&
          !tags.any(isBadTranslation);
      if (descOk || tagsOk) {
        transCache[key] = {
          'desc': descOk ? desc : '',
          'tags': tagsOk ? tags : asStrList(r['tags']),
        };
        while (transCache.length > 200) {
          transCache.remove(transCache.keys.first);
        }
        await _saveTrans();
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _transInFlight.remove(key);
    }
  }
}

void unawaited(Future<void> f) {}

final store = Store();

class AsmrApp extends StatefulWidget {
  const AsmrApp({super.key});
  @override
  State<AsmrApp> createState() => _AsmrAppState();
}

class _AsmrAppState extends State<AsmrApp> {
  @override
  void initState() {
    super.initState();
    store.load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final themeName = asStr(store.settings['theme']);
        return MaterialApp(
          title: '听羽',
          debugShowCheckedModeBanner: false,
          themeMode: themeName == 'dark'
              ? ThemeMode.dark
              : themeName == 'auto'
                  ? ThemeMode.system
                  : ThemeMode.light,
          theme: _theme(false),
          darkTheme: _theme(true),
          home: const HomeShell(),
        );
      },
    );
  }

  ThemeData _theme(bool dark) {
    final p = Pal(dark);
    return ThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.bg,
      fontFamily: 'NotoSansSC',
      fontFamilyFallback: const ['Noto Sans TC', 'Noto Sans CJK TC', 'Noto Sans JP', 'sans-serif'],
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _pink,
        brightness: dark ? Brightness.dark : Brightness.light,
        surface: p.card,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.card, elevation: 0),
      dialogTheme: DialogThemeData(backgroundColor: p.card, elevation: 0),
    );
  }
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontFamily: 'NotoSansSC')),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
}

Future<void> openUrl(BuildContext context, String url) async {
  var ok = false;
  try {
    ok = await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
  } catch (_) {}
  if (!ok && context.mounted) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) toast(context, store.t('openFail'));
  }
}

/// 试听：jump to this work on asmr-300 (RJ direct, else works search).
Future<void> openTrial(BuildContext context, Json r) async {
  var code = asStr(r['externalId']).toUpperCase();
  if (!RegExp(r'^(RJ|VJ|BJ)\d{6,8}$').hasMatch(code)) {
    final hay = '${asJson(r['externalIds'])['dlsite']} ${r['externalUrl']}';
    code = RegExp(r'(RJ|VJ|BJ)\d{6,8}', caseSensitive: false)
            .firstMatch(hay)?.group(0)?.toUpperCase() ?? '';
  }
  final url = code.isNotEmpty
      ? 'https://asmr-300.com/work/$code'
      : 'https://asmr-300.com/works?search=${Uri.encodeComponent(asStr(r['title']))}';
  var ok = false;
  try {
    ok = await _channel.invokeMethod<bool>('openTrial', {'url': url}) ?? false;
  } catch (_) {}
  if (!ok && context.mounted) openUrl(context, url);
}

// ---------- shared widgets ----------

class GreenSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const GreenSwitch({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 51,
        height: 31,
        decoration: BoxDecoration(
          color: value ? _green : const Color(0xFFE7DFD3),
          borderRadius: BorderRadius.circular(99),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.all(2.5),
            width: 26,
            height: 26,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}

String coverThumbUrl(String url) {
  var u = url.trim();
  if (u.startsWith('//')) u = 'https:$u';
  if (u.startsWith('http://')) u = 'https://${u.substring(7)}';
  // VNDB full cover ~188KB vs thumbnail ~64KB (measured): lists use thumb.
  if (u.contains('t.vndb.org/cv/')) u = u.replaceFirst('/cv/', '/cv.t/');
  return u;
}

final Set<String> _coverDlInFlight = {};
File _coverCacheFile(String url) {
  var h = 0x811c9dc5;
  for (final c in url.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return File('${Directory.systemTemp.path}/asmr_covers/${h.toRadixString(16)}.img');
}

void prefetchCover(String url) {
  final u = coverThumbUrl(url);
  if (u.isEmpty || _coverDlInFlight.contains(u)) return;
  final f = _coverCacheFile(u);
  if (f.existsSync() && f.lengthSync() > 0) return;
  _coverDlInFlight.add(u);
  () async {
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(Uri.parse(u));
      req.headers.set('User-Agent',
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
        if (bytes.isNotEmpty) {
          await f.parent.create(recursive: true);
          await f.writeAsBytes(bytes, flush: true);
        }
      }
      client.close(force: true);
    } catch (_) {
    } finally {
      _coverDlInFlight.remove(u);
    }
  }();
}

class CoverImage extends StatefulWidget {
  final String url;
  final bool hidden;
  final double radius;
  final bool full;
  const CoverImage(
      {super.key, required this.url, this.hidden = false, this.radius = 10, this.full = false});
  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  int _attempt = 0;
  Timer? _retryTimer;

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  String get _url {
    var u = widget.url.trim();
    if (u.startsWith('//')) u = 'https:$u';
    if (u.startsWith('http://')) u = 'https://${u.substring(7)}';
    return widget.full ? u : coverThumbUrl(u);
  }

  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    Widget child;
    if (widget.hidden) {
      child = Center(
          child: Text(store.t('hidden'),
              style: TextStyle(color: p.faint, fontSize: 12)));
    } else if (_url.isEmpty) {
      child = Center(
          child: Icon(Icons.menu_book_outlined, color: p.faint, size: 30));
    } else if (_coverCacheFile(_url).existsSync() &&
        _coverCacheFile(_url).lengthSync() > 0) {
      child = Image.file(_coverCacheFile(_url),
          fit: BoxFit.cover,
          cacheWidth: 420,
          errorBuilder: (_, __, ___) => Container(color: p.coverBg));
    } else {
      prefetchCover(_url);
      child = Image.network(
        _url,
        key: ValueKey('$_url#$_attempt'),
        fit: BoxFit.cover,
        cacheWidth: 420,
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
          'Accept': 'image/avif,image/webp,image/png,image/jpeg,*/*',
        },
        frameBuilder: (_, w, frame, wasSync) => frame == null
            ? Container(color: p.coverBg)
            : AnimatedOpacity(
                opacity: 1,
                duration: const Duration(milliseconds: 180),
                child: w),
        errorBuilder: (_, __, ___) {
          if (_attempt < 2) {
            _retryTimer?.cancel();
            _retryTimer = Timer(Duration(milliseconds: 700 * (_attempt + 1)), () {
              if (mounted) setState(() => _attempt++);
            });
            return Container(color: p.coverBg);
          }
          return GestureDetector(
            onTap: () => setState(() => _attempt = 0),
            child: Center(
                child: Icon(Icons.broken_image_outlined,
                    color: p.faint, size: 26)),
          );
        },
        loadingBuilder: (_, w, prog) =>
            prog == null ? w : Container(color: p.coverBg),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Container(
        decoration: BoxDecoration(
          color: p.coverBg,
          border: Border.all(color: p.line),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        child: child,
      ),
    );
  }
}

/// Aligned cover-wall card: cover 3:4, status pill, heart, title fixed
/// 2 lines, meta fixed 1 line. No NSFW badge here (detail only).
class WorkCard extends StatelessWidget {
  final Json work;
  final Json? libRecord;
  final VoidCallback onTap;
  final Widget? footer;
  const WorkCard({
    super.key,
    required this.work,
    required this.libRecord,
    required this.onTap,
    this.footer,
  });
  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    final hide = asBool(work['nsfw']) && !store.nsfwOn;
    final title = store.workTitle(work);
    final rating = libRecord != null ? asDouble(libRecord!['rating']) : 0.0;
    final score = asDouble(work['score']);
    final year = workYear(work);
    var devRaw = asStrList(work['voiceActors']).isNotEmpty
        ? asStrList(work['voiceActors']).first
        : asStr(work['developer']);
    if (devRaw.isEmpty && libRecord != null) {
      devRaw = asStrList(libRecord!['voiceActors']).isNotEmpty
          ? asStrList(libRecord!['voiceActors']).first
          : asStr(libRecord!['developer']);
    }
    final dev = store.devLabel(devRaw.split(' / ').first.trim());
    // meta: left part ellipsizes, rating pinned right so ★ never gets cut
    final String metaLeft;
    final String metaRight;
    if (libRecord != null) {
      metaLeft = dev.isNotEmpty ? dev : year;
      metaRight = rating > 0
          ? '★ ${rating.toStringAsFixed(rating % 1 == 0 ? 0 : 1)}'
          : store.t('unrated');
    } else {
      metaLeft = dev.isNotEmpty ? dev : year;
      metaRight = score > 0 ? '★ ${score.toStringAsFixed(1)}' : '';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: GestureDetector(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                    url: (libRecord != null &&
                            asStr(libRecord!['coverUrl']).isNotEmpty)
                        ? asStr(libRecord!['coverUrl'])
                        : asStr(work['coverUrl']),
                    hidden: hide),
                if (libRecord != null)
                  Positioned(
                    top: 7,
                    left: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(store.tStatus(asStr(libRecord!['status'])),
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xFF333333), height: 1.35)),
                    ),
                  ),
                if (libRecord != null && asBool(libRecord!['favorite']))
                  const Positioned(
                    bottom: 7,
                    right: 8,
                    child: Icon(Icons.favorite, size: 15, color: _pink),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 34,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w500, color: p.ink),
          ),
        ),
        SizedBox(
          height: 15,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  metaLeft,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, height: 1.35, color: p.faint),
                ),
              ),
              if (metaRight.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  metaRight,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: p.grey),
                ),
              ],
            ],
          ),
        ),
        if (footer != null) footer!,
      ],
    );
  }
}

/// Cell height fits cover(3:4)+gap6+title34+meta15(+footer39) exactly;
/// fixed childAspectRatio was too short on phones and rows overlapped.
double coverCellExtent(double width, int cols, {bool hasFooter = false}) {
  final colW = (width - 40 - 12 * (cols - 1)) / cols;
  return colW + 6 + 34 + 15 + (hasFooter ? 39 : 0) + 2;
}

Widget coverGrid({
  required int cols,
  required int count,
  required Widget Function(int i) builder,
  bool hasFooter = false,
}) {
  return LayoutBuilder(
    builder: (context, c) {
      // tablet: 5-6 columns on wide screens
      final effCols = c.maxWidth >= 900 ? 6 : (c.maxWidth >= 640 ? 5 : cols);
      final pad = c.maxWidth >= 640 ? 32.0 : 20.0;
      return GridView.builder(
      padding: EdgeInsets.fromLTRB(pad, 14, pad, 150),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: effCols,
        crossAxisSpacing: 14,
        mainAxisSpacing: 18,
        mainAxisExtent: coverCellExtent(c.maxWidth - (pad - 20) * 2, effCols, hasFooter: hasFooter),
      ),
      itemCount: count,
      itemBuilder: (_, i) => builder(i),
      );
    },
  );
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 22, 0, 8),
      child: Text(text,
          style: TextStyle(fontSize: 12.5, color: p.faint, fontWeight: FontWeight.w500)),
    );
  }
}

class CardBox extends StatelessWidget {
  final List<Widget> children;
  const CardBox({super.key, required this.children});
  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, indent: 16, color: p.line));
      rows.add(children[i]);
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: p.card,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(children: rows),
    );
  }
}

class SettingRow extends StatelessWidget {
  final String title;
  final String? desc;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  const SettingRow({
    super.key,
    required this.title,
    this.desc,
    this.trailing,
    this.onTap,
    this.danger = false,
  });
  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 14.5, color: danger ? _red : p.ink)),
                  if (desc != null && desc!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(desc!,
                          style: TextStyle(fontSize: 12, color: p.faint, height: 1.4)),
                    ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
            if (onTap != null && trailing == null)
              Icon(Icons.chevron_right, size: 18, color: p.faint),
          ],
        ),
      ),
    );
  }
}

Future<String?> promptText(BuildContext context, String title,
    {String initial = '', String hint = ''}) {
  final ctl = TextEditingController(text: initial);
  final p = store.pal(context);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: TextStyle(fontSize: 16, color: p.ink)),
      content: TextField(
        controller: ctl,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(store.t('cancel'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
            child: Text(store.t('save'))),
      ],
    ),
  );
}

Future<bool> confirmDialog(BuildContext context, String text) async {
  final p = store.pal(context);
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(text, style: TextStyle(color: p.ink, height: 1.5)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(store.t('cancel'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(store.t('delete'), style: const TextStyle(color: _red))),
      ],
    ),
  );
  return r ?? false;
}

void pushPage(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

// ---------- shell ----------

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _nav = 0;

  @override
  Widget build(BuildContext context) {
    final p = store.pal(context);
    final pages = [
      const LibraryPage(),
      const SearchPage(),
      const StatsPage(),
      const ManagePage(),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            IndexedStack(index: _nav, children: pages),
            Positioned(
              left: 0,
              right: 0,
              bottom: 18,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: p.card.withValues(alpha: 0.96),
                    border: Border.all(color: p.line),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, icon) in [
                        (0, Icons.grid_view_rounded),
                        (1, Icons.search),
                        (2, Icons.bar_chart),
                        (3, Icons.settings_outlined),
                      ]) ...[
                        GestureDetector(
                          onTap: () => setState(() => _nav = i),
                          child: Container(
                            width: 52,
                            height: 42,
                            decoration: BoxDecoration(
                              color: _nav == i ? p.ink : Colors.transparent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Icon(icon,
                                size: 21, color: _nav == i ? p.bg : p.faint),
                          ),
                        ),
                      ],
                    ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
    );
  }
}

// ---------- library ----------

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _tab = '全部';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) store.ensureOfficialNames(force: true);
    });
  }

  List<Json> get _filtered {
    var list = store.records;
    if (_tab == '收藏') {
      list = list.where((r) => asBool(r['favorite'])).toList();
    } else if (kStatuses.contains(_tab)) {
      list = list.where((r) => asStr(r['status']) == _tab).toList();
    } else if (_tab != '全部') {
      list = list.where((r) => asStrList(r['categories']).contains(_tab)).toList();
    }
    if (asStr(store.settings['sort']) == 'rating') {
      list.sort((a, b) => asDouble(b['rating']).compareTo(asDouble(a['rating'])));
    } else {
      list.sort((a, b) => asInt(b['updatedAt']).compareTo(asInt(a['updatedAt'])));
    }
    return list;
  }

  Future<void> _newCategory() async {
    final name = await promptText(context, store.t('newCat'));
    if (name == null || name.isEmpty) return;
    if (!store.categories.contains(name)) {
      store.data['categories'] = [...store.categories, name];
      store.changed();
    }
    setState(() => _tab = name);
  }

  Future<void> _categoryMenu(String cat) async {
    final p = store.pal(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(cat,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600, color: p.ink)),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined, size: 20),
              title: Text(store.t('rename')),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, size: 20, color: _red),
              title: Text(store.t('delete'), style: const TextStyle(color: _red)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'delete') {
      store.data['categories'] = store.categories.where((c) => c != cat).toList();
      final list = store.records;
      for (final r in list) {
        r['categories'] = asStrList(r['categories']).where((c) => c != cat).toList();
      }
      store.data['records'] = list;
      setState(() => _tab = '全部');
      store.changed();
    } else if (action == 'rename') {
      final name = await promptText(context, store.t('rename'), initial: cat);
      if (name == null || name.isEmpty || name == cat) return;
      store.data['categories'] =
          store.categories.map((c) => c == cat ? name : c).toList();
      final list = store.records;
      for (final r in list) {
        r['categories'] =
            asStrList(r['categories']).map((c) => c == cat ? name : c).toList();
      }
      store.data['records'] = list;
      setState(() => _tab = name);
      store.changed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final records = store.records;
        final rated = records.where((r) => asDouble(r['rating']) > 0).toList();
        final avg = rated.isEmpty
            ? '—'
            : (rated.fold<double>(0, (s, r) => s + asDouble(r['rating'])) / rated.length)
                .toStringAsFixed(1);
        final tabs = ['全部', '收藏', ...kStatuses, ...store.categories];
        if (!tabs.contains(_tab)) _tab = '全部';
        final list = _filtered;
        final cols = asInt(store.settings['cols']).clamp(2, 4);

        Widget stat(String v, String label) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(v,
                    style: TextStyle(
                        fontSize: 21, fontWeight: FontWeight.w600, color: p.ink)),
                Text(label, style: TextStyle(fontSize: 11.5, color: p.faint)),
              ],
            );

        String tabLabel(String x) {
          if (x == '全部') return store.t('all');
          if (x == '收藏') return store.t('favorites');
          if (kStatuses.contains(x)) return store.tStatus(x);
          return x;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Row(
                children: [
                  stat(
                      '${records.where((r) => asStr(r['status']) == '已听完').length}',
                      store.t('played')),
                  const SizedBox(width: 30),
                  stat('${records.where((r) => asStr(r['status']) == '想听').length}',
                      store.tStatus('想听')),
                  const SizedBox(width: 30),
                  stat(avg, store.t('avgScore')),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line))),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    for (final x in tabs)
                      GestureDetector(
                        onTap: () => setState(() => _tab = x),
                        onLongPress: store.categories.contains(x)
                            ? () => _categoryMenu(x)
                            : null,
                        child: Container(
                          margin: const EdgeInsets.only(right: 22),
                          padding: const EdgeInsets.only(bottom: 9),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: x == _tab ? p.ink : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Text(
                            tabLabel(x),
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.2,
                              color: x == _tab ? p.ink : p.grey,
                              fontWeight:
                                  x == _tab ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    GestureDetector(
                      onTap: _newCategory,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Text('＋',
                            style: TextStyle(fontSize: 14.5, color: p.faint)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Text(store.t('emptyLibrary'),
                          style: TextStyle(color: p.faint, fontSize: 13.5)))
                  : coverGrid(
                      cols: cols,
                      count: list.length,
                      builder: (i) => WorkCard(
                        work: list[i],
                        libRecord: list[i],
                        onTap: () => pushPage(
                            context, DetailPage(recordId: asStr(list[i]['id']))),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ---------- search ----------

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _kw = TextEditingController();
  List<Json> _results = [];
  bool _searching = false;

  Future<void> _doSearch() async {
    final kw = _kw.text.trim();
    if (kw.isEmpty) return;
    setState(() => _searching = true);
    final results = await runSearch(kw, store.settings, store.server);
    if (!mounted) return;
    setState(() {
      _results = results;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final list = _results;

        InputDecoration deco(String hint) => InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: p.faint, fontSize: 14),
              filled: true,
              fillColor: p.card,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: p.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: p.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: p.faint),
              ),
            );

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          children: [
            Text(store.t('explore'),
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w600, color: p.ink)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _kw,
                    decoration: deco(store.t('searchPh')),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _doSearch(),
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: _doSearch,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                    decoration: BoxDecoration(
                        color: p.ink, borderRadius: BorderRadius.circular(16)),
                    child: Text(store.t('search'),
                        style: TextStyle(fontSize: 14, color: p.bg)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_searching)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 50),
                child: Center(
                    child: Text(store.t('searching'),
                        style: TextStyle(color: p.faint, fontSize: 13.5))),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 50),
                child: Center(
                    child: Text(store.t('emptySearch'),
                        style: TextStyle(color: p.faint, fontSize: 13.5))),
              )
            else
              for (final r in list) _resultRow(context, r),
          ],
        );
      },
    );
  }

  Widget _resultRow(BuildContext context, Json r) {
    final p = store.pal(context);
    final lib = store.libRecordFor(r);
    final hide = asBool(r['nsfw']) && !store.nsfwOn;
    final title = store.workTitle(r);
    final sub = [
      if (asStrList(r['voiceActors']).isNotEmpty)
        asStrList(r['voiceActors']).join(' / '),
      if (asStr(r['developer']).isNotEmpty) store.devLabel(asStr(r['developer'])),
      if (workYear(r).isNotEmpty) workYear(r),
      asStrList(r['sources']).join(' · '),
    ].join(' · ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (lib != null) {
          pushPage(context, DetailPage(recordId: asStr(lib['id'])));
        } else {
          pushPage(context, DetailPage(preview: r));
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration:
            BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
        child: Row(
          children: [
            SizedBox(
              width: 62,
              child: AspectRatio(
                aspectRatio: 1,
                child: CoverImage(url: asStr(r['coverUrl']), hidden: hide, radius: 9),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w500, color: p.ink)),
                  const SizedBox(height: 4),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.faint)),
                  if (asStrList(r['tags']).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in asStrList(r['tags'])
                            .where((x) => !isBlockedTagName(x))
                            .take(4))
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                                color: p.chip,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text(store.tagLabel(tag),
                                style: TextStyle(fontSize: 10.5, color: p.grey)),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (lib != null)
              Text(store.t('added'),
                  style: TextStyle(fontSize: 13, color: p.faint))
            else
              GestureDetector(
                onTap: () {
                  final added = store.addWork(r);
                  toast(context,
                      added == null ? store.t('alreadyLib') : store.t('addedLib'));
                  setState(() {});
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                      color: p.ink, borderRadius: BorderRadius.circular(99)),
                  child: Text(store.t('join'),
                      style: TextStyle(fontSize: 13, color: p.bg)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}


// ---------- detail ----------

class DetailPage extends StatefulWidget {
  final String? recordId;
  final Json? preview;
  const DetailPage({super.key, this.recordId, this.preview});
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  bool _showOriginal = false;
  final _reviewCtl = TextEditingController();
  bool _reviewInit = false;

  Json? get _record =>
      widget.recordId == null ? null : store.recordById(widget.recordId!);
  Json get _work => _record ?? widget.preview ?? {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final w = _work;
      if (asStr(w['description']).isEmpty) {
        final vid = asStr(asJson(w['externalIds'])['vndb']);
        final desc = await fetchVndbDescription(vid);
        if (desc.isNotEmpty && mounted) {
          setState(() => w['description'] = desc);
          final rec = _record;
          if (rec != null) {
            store.updateRecord(asStr(rec['id']), (x) => x['description'] = desc);
          }
        }
      }
      final rec0 = _record;
      if (rec0 != null) {
        await store.refreshFromDlsite(rec0);
        if (mounted) setState(() {});
      } else if (widget.preview != null &&
          (asStrList(w['voiceActors']).isEmpty ||
              asStrList(w['tags']).isEmpty ||
              titleZhRankOf(w) > 2 ||
              asStr(w['developer']).isEmpty)) {
        final code = asStr(w['externalId']).toUpperCase();
        if (RegExp(r'^(RJ|VJ|BJ)\d{6,8}$').hasMatch(code)) {
          final fresh = await fetchDlsiteWork(code, withPage: true)
              .timeout(const Duration(seconds: 15), onTimeout: () => null)
              .catchError((_) => null);
          if (fresh != null && mounted) {
            setState(() {
              for (final k in ['developer', 'voiceActors', 'tags', 'description', 'titleZh', 'titleZhRank']) {
                final v = fresh[k];
                if (v is String && v.isNotEmpty) w[k] = v;
                if (v is List && v.isNotEmpty) w[k] = v;
              }
            });
          }
        }
      }
      if (store.detailNeedsTrans(_work)) store.ensureTranslation(_work);
    });
  }

  void _openBuy(BuildContext context, Json r) {
    final p = store.pal(context);
    final (buy, info) = buyLinks(r, store.t('search'), store.t('infoSection'));
    Widget row(List<String> link, {bool last = false}) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Navigator.pop(context);
            openUrl(context, link[1]);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15),
            decoration: last
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.line, width: 0.6))),
            child: Row(
              children: [
                Expanded(
                    child: Text(link[0],
                        style: TextStyle(fontSize: 15, color: p.ink))),
                Icon(Icons.chevron_right, size: 18, color: p.faint),
              ],
            ),
          ),
        );
    Widget section(String label, List<List<String>> links) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 20, 0, 4),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.faint)),
            ),
            for (var i = 0; i < links.length; i++)
              row(links[i], last: i == links.length - 1),
          ],
        );
    showModalBottomSheet(
      context: context,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                      color: p.line, borderRadius: BorderRadius.circular(99)),
                ),
              ),
              const SizedBox(height: 16),
              Text(store.t('extLink'),
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w600, color: p.ink)),
              section(store.t('buySection'), buy),
              if (info.isNotEmpty) section(store.t('infoSection'), info),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final record = _record;
        final r = _work;
        if (r.isEmpty) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(child: Text(store.t('emptyLibrary'))),
          );
        }
        if (record != null && !_reviewInit) {
          _reviewCtl.text = asStr(record['review']);
          _reviewInit = true;
        }
        final isPreview = record == null;
        final hide = asBool(r['nsfw']) && !store.nsfwOn;
        final title = store.workTitle(r);
        final cached = store.cachedTrans(r);
        final origDesc = cleanDescription(r['description']);
        final transDesc = cached == null ? '' : asStr(cached['desc']);
        final hasTrans = transDesc.isNotEmpty ||
            (cached != null &&
                jsonEncode(asStrList(cached['tags'])) !=
                    jsonEncode(asStrList(r['tags'])));
        final showDesc = hide
            ? ''
            : (!_showOriginal && transDesc.isNotEmpty ? transDesc : origDesc);
        final origTagsAll = asStrList(r['tags']);
        final showTags = _showOriginal
            ? origTagsAll
            : origTagsAll.map(store.tagLabel).toList();
        final meta = tagsMetaOf(r);
        String tagIdFor(String displayTag, int i) {
          // translated tags keep order; map back to original meta by index/name
          final origTags = asStrList(r['tags']);
          final origName =
              i < origTags.length ? origTags[i] : displayTag;
          for (final m in meta) {
            if (m['name'] == origName) return m['id']!;
          }
          return '';
        }

        String origTagName(int i) {
          final origTags = asStrList(r['tags']);
          return i < origTags.length ? origTags[i] : showTags[i];
        }

        Widget chip(String label,
            {bool on = false,
            VoidCallback? onTap,
            VoidCallback? onLongPress,
            Color? color}) {
          return GestureDetector(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: on ? p.ink : p.chip,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12.5, color: color ?? (on ? p.bg : p.grey))),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              if (record != null)
                IconButton(
                  icon: Icon(
                    asBool(record['favorite'])
                        ? Icons.favorite
                        : Icons.favorite_border,
                    color: asBool(record['favorite']) ? _pink : p.grey,
                    size: 22,
                  ),
                  onPressed: () => store.updateRecord(
                      asStr(record['id']),
                      (x) => x['favorite'] = !asBool(x['favorite'])),
                ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 60),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: MediaQuery.of(context).size.width >= 840 ? 220 : 128,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CoverImage(
                              url: asStr(r['coverFull']).isNotEmpty
                                  ? asStr(r['coverFull'])
                                  : asStr(r['coverUrl']),
                              hidden: hide,
                              radius: 12,
                              full: true),
                          if (asBool(r['nsfw']))
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _red,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Text('NSFW',
                                    style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                                color: p.ink)),
                        if (asStr(r['title']).isNotEmpty &&
                            asStr(r['title']) != title)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(asStr(r['title']),
                                style: TextStyle(fontSize: 12.5, color: p.faint)),
                          ),
                        if (asStr(r['altTitle']).isNotEmpty &&
                            asStr(r['altTitle']) != title &&
                            asStr(r['altTitle']) != asStr(r['title']))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(asStr(r['altTitle']),
                                style: TextStyle(fontSize: 12.5, color: p.faint)),
                          ),
                        const SizedBox(height: 10),
                        if (asStr(r['developer']).isNotEmpty)
                          Row(children: [
                            Text('${store.t('developer')}  ',
                                style: TextStyle(fontSize: 12.5, color: p.faint)),
                            Flexible(
                              child: GestureDetector(
                                onTap: () => pushPage(context,
                                    DeveloperPage(name: asStr(r['developer']))),
                                child: Text(store.devLabel(asStr(r['developer'])),
                                    style: const TextStyle(
                                        fontSize: 13.5, color: _pink)),
                              ),
                            ),
                          ]),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${store.t('voiceActor')}  ',
                                style: TextStyle(fontSize: 12.5, color: p.faint)),
                            Expanded(
                              child: asStrList(r['voiceActors']).isEmpty
                                  ? Text('—',
                                      style: TextStyle(
                                          fontSize: 13, color: p.faint))
                                  : Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      children: [
                                        for (final va
                                            in asStrList(r['voiceActors']))
                                          GestureDetector(
                                            onTap: () => pushPage(context,
                                                DeveloperPage(name: va)),
                                            child: Text(va,
                                                style: const TextStyle(
                                                    fontSize: 13,
                                                    color: _pink)),
                                          ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          [
                            if (workYear(r).isNotEmpty)
                              store.t('released', {'y': workYear(r)}),
                            asBool(r['nsfw'])
                                ? store.t('nsfwWork')
                                : store.t('allAges'),
                          ].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: p.grey),
                        ),
                        if (asStrList(r['sources']).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final s in asStrList(r['sources']))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                      color: p.chip,
                                      borderRadius: BorderRadius.circular(99)),
                                  child: Text(s,
                                      style: TextStyle(
                                          fontSize: 10.5, color: p.grey)),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              GestureDetector(
                onTap: () => openTrial(context, r),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    color: p.card,
                    border: Border.all(color: p.line),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.headphones_outlined, size: 18, color: _pink),
                      const SizedBox(width: 8),
                      Text(store.t('trial'),
                          style: TextStyle(fontSize: 14.5, color: p.ink)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (isPreview)
                GestureDetector(
                  onTap: () {
                    final added = store.addWork(r);
                    if (added == null) {
                      toast(context, store.t('alreadyLib'));
                    } else {
                      toast(context, store.t('addedLib'));
                      Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                DetailPage(recordId: asStr(added['id']))),
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                        color: p.ink, borderRadius: BorderRadius.circular(16)),
                    child: Center(
                      child: Text(store.t('previewAdd'),
                          style: TextStyle(fontSize: 14.5, color: p.bg)),
                    ),
                  ),
                ),
              if (record != null) ...[
                SectionLabel(store.t('status')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in kStatuses)
                      chip(store.tStatus(s),
                          on: asStr(record['status']) == s,
                          onTap: () => store.updateRecord(
                              asStr(record['id']), (x) => x['status'] = s)),
                  ],
                ),
                SectionLabel(store.t('rating')),
                Row(
                  children: [
                    for (var i = 1; i <= 10; i++)
                      GestureDetector(
                        onTap: () => store.updateRecord(
                            asStr(record['id']),
                            (x) => x['rating'] =
                                asDouble(x['rating']) == i ? 0 : i),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: Icon(
                            asDouble(record['rating']) >= i
                                ? Icons.star
                                : Icons.star_border,
                            size: 24,
                            color: asDouble(record['rating']) >= i
                                ? const Color(0xFFF5A623)
                                : p.faint,
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(
                      asDouble(record['rating']) > 0
                          ? asDouble(record['rating']).toStringAsFixed(
                              asDouble(record['rating']) % 1 == 0 ? 0 : 1)
                          : store.t('unrated'),
                      style: TextStyle(fontSize: 13, color: p.grey),
                    ),
                  ],
                ),
                SectionLabel(store.t('categories')),
                if (store.categories.isEmpty)
                  Text(store.t('noCats'),
                      style: TextStyle(fontSize: 12.5, color: p.faint))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in store.categories)
                        chip(c,
                            on: asStrList(record['categories']).contains(c),
                            onTap: () => store.updateRecord(asStr(record['id']),
                                (x) {
                                  final cats = asStrList(x['categories']);
                                  if (cats.contains(c)) {
                                    cats.remove(c);
                                  } else {
                                    cats.add(c);
                                  }
                                  x['categories'] = cats;
                                })),
                    ],
                  ),
                SectionLabel(store.t('review')),
                TextField(
                  controller: _reviewCtl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: store.t('reviewPh'),
                    hintStyle: TextStyle(color: p.faint, fontSize: 14),
                    filled: true,
                    fillColor: p.card,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: p.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: p.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: p.faint),
                    ),
                  ),
                  onChanged: (v) {
                    // debounce-ish: save on unfocus/submit via onEditingComplete
                  },
                  onEditingComplete: () => store.updateRecord(
                      asStr(record['id']), (x) => x['review'] = _reviewCtl.text),
                  onTapOutside: (_) => store.updateRecord(
                      asStr(record['id']), (x) => x['review'] = _reviewCtl.text),
                ),
              ],
              if (showTags.isNotEmpty) ...[
                SectionLabel(store.t('tags')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < showTags.length; i++)
                      if (!isBlockedTagName(origTagName(i)))
                        chip(
                          showTags[i],
                          onLongPress: showTags[i] != origTagName(i)
                              ? () => toast(context, origTagName(i))
                              : null,
                          onTap: () => pushPage(
                            context,
                            TagPage(
                              name: origTagName(i),
                              id: tagIdFor(showTags[i], i),
                              related: meta
                                  .where((m) => !isBlockedTagName(m['name']!))
                                  .toList(),
                            ),
                          ),
                        ),
                    if (asBool(r['nsfw']))
                      chip('NSFW', color: _red),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              GestureDetector(
                onTap: () => _openBuy(context, r),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: p.card,
                    border: Border.all(color: p.line),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: Text(store.t('extLink'),
                        style: TextStyle(fontSize: 14.5, color: p.ink)),
                  ),
                ),
              ),
              if (record != null) ...[
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () async {
                    if (await confirmDialog(context, store.t('delConfirm'))) {
                      store.deleteRecord(asStr(record['id']));
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: p.card,
                      border: Border.all(color: p.line),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Text(store.t('delRecord'),
                          style: const TextStyle(fontSize: 14.5, color: _red)),
                    ),
                  ),
                ),
              ],
            ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------- developer / tag listing pages ----------

class _ListingState {
  List<Json> works = [];
  bool loading = true;
  bool error = false;
  String tab = 'all'; // all | rating | year
  int showCount = 60; // cap built cards so 200 covers don't flood at once
}

Widget _listingBody(
  BuildContext context,
  _ListingState st,
  void Function(void Function()) setState,
  String emptyText, {
  VoidCallback? onRetry,
}) {
  final p = store.pal(context);
  final visible = st.works
      .where((w) =>
          (store.nsfwOn || !asBool(w['nsfw'])) &&
          (!isBlockedWork(w) || store.libRecordFor(w) != null))
      .toList();
  final tabs = [
    ('all', store.t('devAll')),
    ('rating', store.t('devByRating')),
    ('year', store.t('devByYear')),
  ];

  Widget card(Json w) {
    final lib = store.libRecordFor(w);
    return WorkCard(
      work: w,
      libRecord: lib,
      onTap: () {
        if (lib != null) {
          pushPage(context, DetailPage(recordId: asStr(lib['id'])));
        } else {
          pushPage(context, DetailPage(preview: w));
        }
      },
      footer: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: GestureDetector(
          onTap: () {
            if (lib != null) {
              pushPage(context, DetailPage(recordId: asStr(lib['id'])));
            } else {
              final added = store.addWork(w);
              toast(context,
                  added == null ? store.t('alreadyLib') : store.t('addedLib'));
              setState(() {});
            }
          },
          child: Container(
            height: 32,
            decoration: BoxDecoration(
              color: lib != null ? p.chip : p.ink,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Center(
              child: Text(
                lib != null ? store.t('devInLibrary') : store.t('devAdd'),
                style: TextStyle(
                    fontSize: 12, color: lib != null ? p.grey : p.bg),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget grid(List<Json> items) => LayoutBuilder(
        builder: (context, c) => GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: c.maxWidth >= 900 ? 6 : (c.maxWidth >= 640 ? 5 : 3),
            crossAxisSpacing: 14,
            mainAxisSpacing: 16,
            mainAxisExtent: coverCellExtent(c.maxWidth, c.maxWidth >= 900 ? 6 : (c.maxWidth >= 640 ? 5 : 3), hasFooter: true),
          ),
          itemCount: items.length > st.showCount ? st.showCount : items.length,
          itemBuilder: (_, i) => card(items[i]),
        ),
      );

  final children = <Widget>[
    Container(
      margin: const EdgeInsets.only(top: 16),
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            for (final (k, label) in tabs)
              GestureDetector(
                onTap: () => setState(() => st.tab = k),
                child: Container(
                  margin: const EdgeInsets.only(right: 22),
                  padding: const EdgeInsets.only(bottom: 9),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: st.tab == k ? p.ink : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(label,
                      style: TextStyle(
                        fontSize: 14.5,
                        color: st.tab == k ? p.ink : p.grey,
                        fontWeight:
                            st.tab == k ? FontWeight.w600 : FontWeight.w400,
                      )),
                ),
              ),
          ],
        ),
      ),
    ),
  ];

  Widget retryBtn() => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: GestureDetector(
          onTap: onRetry,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
            decoration: BoxDecoration(
                color: p.chip, borderRadius: BorderRadius.circular(99)),
            child: Text(store.t('retry'),
                style: TextStyle(fontSize: 13, color: p.grey)),
          ),
        ),
      );
  if (st.loading && visible.isEmpty) {
    children.add(Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.faint)),
        const SizedBox(width: 8),
        Text(store.t('devLoading'),
            style: TextStyle(color: p.faint, fontSize: 13.5)),
      ])),
    ));
  } else if (visible.isEmpty) {
    children.add(Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(st.error ? store.t('devLoadFail') : emptyText,
            style: TextStyle(color: p.faint, fontSize: 13.5)),
        if (st.error && onRetry != null) retryBtn(),
      ])),
    ));
  } else if (st.tab == 'year') {
    final groups = <String, List<Json>>{};
    for (final w in visible) {
      final y = workYear(w).isEmpty ? store.t('devNoYear') : workYear(w);
      groups.putIfAbsent(y, () => []).add(w);
    }
    final years = groups.keys.toList()
      ..sort((a, b) => (int.tryParse(b) ?? 0).compareTo(int.tryParse(a) ?? 0));
    for (final y in years) {
      final items = groups[y]!
        ..sort((a, b) => asDouble(b['score']).compareTo(asDouble(a['score'])));
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        child: Text(y,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, color: p.ink)),
      ));
      children.add(grid(items));
    }
  } else {
    final sorted = [...visible];
    if (st.tab == 'rating') {
      sorted.sort((a, b) {
        final c = asDouble(b['score']).compareTo(asDouble(a['score']));
        return c != 0
            ? c
            : asStr(a['releaseDate']).compareTo(asStr(b['releaseDate']));
      });
    } else {
      sorted.sort((a, b) {
        final c = asStr(a['releaseDate'].toString().isEmpty
                ? '9999'
                : a['releaseDate'])
            .compareTo(
                asStr(b['releaseDate'].toString().isEmpty ? '9999' : b['releaseDate']));
        return c != 0
            ? c
            : asDouble(b['score']).compareTo(asDouble(a['score']));
      });
    }
    children.add(grid(sorted));
  }
  if (st.loading && visible.isNotEmpty) {
    children.add(Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.faint)),
        const SizedBox(width: 7),
        Text(store.t('devLoading'),
            style: TextStyle(color: p.faint, fontSize: 12)),
      ])),
    ));
  } else if (st.error && visible.isNotEmpty && onRetry != null) {
    children.add(Center(child: retryBtn()));
  }
  if (visible.length > st.showCount) {
    children.add(Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: GestureDetector(
        onTap: () => setState(() => st.showCount += 60),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: p.card,
            border: Border.all(color: p.line),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Center(
            child: Text('${store.t('devAll')} ${st.showCount} / ${visible.length} ›',
                style: TextStyle(fontSize: 13, color: p.grey)),
          ),
        ),
      ),
    ));
  }
  children.add(const SizedBox(height: 60));
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
}

Widget _listingHeader(BuildContext context, String avatar, String title,
    String subtitle, int total, int collected) {
  final p = store.pal(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: const Color(0xFFF7E8EE),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Text(avatar,
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w600, color: _pink)),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w600, color: p.ink)),
              if (subtitle.isNotEmpty)
                Text(subtitle,
                    style: TextStyle(fontSize: 12.5, color: p.faint)),
              const SizedBox(height: 2),
              Text(store.t('devCount', {'n': total, 'm': collected}),
                  style: TextStyle(fontSize: 12.5, color: p.grey)),
            ],
          ),
        ),
      ],
    ),
  );
}

class DeveloperPage extends StatefulWidget {
  final String name;
  const DeveloperPage({super.key, required this.name});
  @override
  State<DeveloperPage> createState() => _DeveloperPageState();
}

class _DeveloperPageState extends State<DeveloperPage> {
  final _st = _ListingState();
  String _original = '';
  static final Map<String, ({List<Json> works, String original})> _cache = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final cached = force ? null : _cache[widget.name];
    if (cached != null) {
      setState(() {
        _st.works = cached.works;
        _original = cached.original;
        _st.loading = false;
      });
      return;
    }
    // local works first so the page is never empty while loading
    final local = store.records
        .where((r) => asStr(r['developer']) == widget.name || asStrList(r['voiceActors']).contains(widget.name))
        .map((r) => {...r})
        .toList();
    if (local.isNotEmpty) setState(() => _st.works = local);
    try {
      // DLsite keyword search by voice-actor / circle name, merged with library
      final dl = await searchDlsite(widget.name, withPage: true, limit: 24)
          .timeout(const Duration(seconds: 25), onTimeout: () => <Json>[])
          .catchError((_) => <Json>[]);
      final matched = dl.where((w) =>
          asStr(w['developer']) == widget.name ||
          asStrList(w['voiceActors']).contains(widget.name)).toList();
      final remote = matched.isNotEmpty ? matched : dl;
      final merged = mergeDevWorks([...remote, ...local]);
      final failed = remote.isEmpty && local.isEmpty;
      if (!failed) _cache[widget.name] = (works: merged, original: '');
      if (!mounted) return;
      setState(() {
        _st.works = merged;
        _original = '';
        _st.loading = false;
        _st.error = failed;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _st.loading = false;
        _st.error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final visible = _st.works
            .where((w) =>
                (store.nsfwOn || !asBool(w['nsfw'])) &&
                (!isBlockedWork(w) || store.libRecordFor(w) != null))
            .toList();
        final collected =
            visible.where((w) => store.libRecordFor(w) != null).length;
        final initial = widget.name.isEmpty ? '?' : widget.name[0].toUpperCase();
        final devTitle = store.devLabel(widget.name);
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: ListView(
            children: [
              _listingHeader(
                  context,
                  initial,
                  devTitle,
                  _original.isNotEmpty
                      ? _original
                      : (devTitle != widget.name ? widget.name : ''),
                  visible.length,
                  collected),
              _listingBody(context, _st, setState, store.t('devEmpty'),
                  onRetry: () => setState(() {
                        _st.loading = true;
                        _st.error = false;
                        _load(force: true);
                      })),
            ],
          ),
        );
      },
    );
  }
}

class TagPage extends StatefulWidget {
  final String name;
  final String id;
  final List<Map<String, String>> related;
  const TagPage({super.key, required this.name, this.id = '', this.related = const []});
  @override
  State<TagPage> createState() => _TagPageState();
}

class _TagPageState extends State<TagPage> {
  final _st = _ListingState();
  late String _name;
  late String _id;
  static final Map<String, List<Json>> _cache = {};

  @override
  void initState() {
    super.initState();
    _name = widget.name;
    _id = widget.id;
    store.ensureTagTranslations(
        [_name, ...widget.related.map((x) => x['name']!)]);
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final cacheKey = _id.isNotEmpty ? _id : _name;
    final cached = force ? null : _cache[cacheKey];
    if (cached != null) {
      setState(() {
        _st.works = cached;
        _st.loading = false;
      });
      return;
    }
    final local = store.records
        .where((r) => asStrList(r['tags']).contains(_name))
        .map((r) => {...r})
        .toList();
    if (local.isNotEmpty) setState(() => _st.works = local);
    try {
      final result = await fetchVndbTag(_name, _id);
      final merged = mergeDevWorks([...result.works, ...local]);
      if (result.id.isNotEmpty) _id = result.id;
      _cache[cacheKey] = merged;
      if (!mounted) return;
      setState(() {
        _st.works = merged;
        _st.loading = false;
        _st.error = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _st.loading = false;
        _st.error = true;
      });
    }
  }

  void _switchTag(Map<String, String> rel) {
    store.ensureTagTranslations([rel['name']!]);
    setState(() {
      _name = rel['name']!;
      _id = rel['id']!;
      _st.works = [];
      _st.loading = true;
      _st.error = false;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final visible = _st.works
            .where((w) =>
                (store.nsfwOn || !asBool(w['nsfw'])) &&
                (!isBlockedWork(w) || store.libRecordFor(w) != null))
            .toList();
        final collected =
            visible.where((w) => store.libRecordFor(w) != null).length;
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: ListView(
            children: [
              _listingHeader(
                  context,
                  '#',
                  store.tagLabel(_name),
                  store.tagLabel(_name) != _name ? _name : '',
                  visible.length,
                  collected),
              if (widget.related.isNotEmpty) ...[
                SectionLabel(store.t('tagRelated')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final rel in widget.related
                          .where((x) => !isBlockedTagName(x['name']!)))
                        GestureDetector(
                          onTap: () => _switchTag(rel),
                          onLongPress: store.tagLabel(rel['name']!) != rel['name']
                              ? () => toast(context, rel['name']!)
                              : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: rel['name'] == _name ? p.ink : p.chip,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(store.tagLabel(rel['name']!),
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color: rel['name'] == _name
                                        ? p.bg
                                        : p.grey)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              _listingBody(context, _st, setState, store.t('tagEmpty'),
                  onRetry: () => setState(() {
                        _st.loading = true;
                        _st.error = false;
                        _load(force: true);
                      })),
            ],
          ),
        );
      },
    );
  }
}

// ---------- stats ----------

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final r = store.records;
        final rated = r.where((x) => asDouble(x['rating']) > 0).toList();
        final avg = rated.isEmpty
            ? '—'
            : (rated.fold<double>(0, (s, x) => s + asDouble(x['rating'])) /
                    rated.length)
                .toStringAsFixed(1);
        final hours = r.fold<double>(0, (s, x) => s + asDouble(x['playtimeHours']));
        final tagCount = <String, int>{};
        for (final x in r) {
          for (final t in asStrList(x['tags'])) {
            if (isBlockedTagName(t)) continue;
            tagCount[t] = (tagCount[t] ?? 0) + 1;
          }
        }
        store.ensureTagTranslations(tagCount.keys.toList());
        final top = tagCount.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        Widget big(String v, String label) => Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: p.card,
                border: Border.all(color: p.line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text(v,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: p.ink)),
                  const SizedBox(height: 3),
                  Text(label, style: TextStyle(fontSize: 11.5, color: p.faint)),
                ],
              ),
            );

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          children: [
            Text(store.t('stats'),
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w600, color: p.ink)),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.15,
              children: [
                big('${r.length}', store.t('totalWorks')),
                big('${r.where((x) => asStr(x['status']) == '已听完').length}',
                    store.t('completed')),
                big(avg, store.t('avgScore')),
                big(hours % 1 == 0 ? '${hours.toInt()}' : hours.toStringAsFixed(1),
                    store.t('totalHours')),
                big('${r.where((x) => asBool(x['favorite'])).length}',
                    store.t('favorites')),
                big('${r.where((x) => asBool(x['nsfw'])).length}', 'NSFW'),
              ],
            ),
            SectionLabel(store.t('statusDist')),
            for (final s in kStatuses)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    SizedBox(
                        width: 64,
                        child: Text(store.tStatus(s),
                            style: TextStyle(fontSize: 13, color: p.grey))),
                    Expanded(
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                            color: p.chip,
                            borderRadius: BorderRadius.circular(99)),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: r.isEmpty
                              ? 0
                              : r.where((x) => asStr(x['status']) == s).length /
                                  r.length,
                          child: Container(
                            decoration: BoxDecoration(
                                color: _pink,
                                borderRadius: BorderRadius.circular(99)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                        width: 28,
                        child: Text(
                            '${r.where((x) => asStr(x['status']) == s).length}',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.ink))),
                  ],
                ),
              ),
            SectionLabel(store.t('tagsTop')),
            if (top.isEmpty)
              Text(store.t('noTags'),
                  style: TextStyle(fontSize: 12.5, color: p.faint))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in top.take(10))
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: p.chip,
                          borderRadius: BorderRadius.circular(99)),
                      child: Text('${store.tagLabel(e.key)} · ${e.value}',
                          style: TextStyle(fontSize: 12.5, color: p.grey)),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

// ---------- manage ----------

class ManagePage extends StatefulWidget {
  const ManagePage({super.key});
  @override
  State<ManagePage> createState() => _ManagePageState();
}

class _ManagePageState extends State<ManagePage> {
  Future<void> _toggleNsfw(bool v) async {
    final s = store.settings;
    if (v &&
        DateTime.now().millisecondsSinceEpoch - asInt(s['nsfwAckAt']) >
            30 * 86400000) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(store.t('nsfwConfirm')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(store.t('cancel'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(store.t('save'))),
          ],
        ),
      );
      if (ok != true) return;
      s['nsfwAckAt'] = DateTime.now().millisecondsSinceEpoch;
    }
    s['nsfw'] = v;
    store.data['settings'] = s;
    store.changed();
  }

  Widget _seg<T>(List<(T, String)> options, T current, ValueChanged<T> onPick) {
    final p = store.pal(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration:
          BoxDecoration(color: p.chip, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (v, label) in options)
            GestureDetector(
              onTap: () => onPick(v),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                decoration: BoxDecoration(
                  color: v == current ? p.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 12.5, color: v == current ? p.ink : p.grey)),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final s = store.settings;
        final enabledCount =
            asJson(s['sources']).values.where((v) => asBool(v)).length;
        const langNames = {
          'system': null,
          'zh-CN': '简体中文',
          'zh-TW': '繁體中文',
          'ja': '日本語',
          'en': 'English',
        };
        return ListView(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 120),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(store.t('manage'),
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: p.ink)),
                  const SizedBox(height: 4),
                  Text(store.t('manageSub'),
                      style: TextStyle(fontSize: 12.5, color: p.faint)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            CardBox(children: [
              SettingRow(
                title: store.t('cloudSync'),
                desc: store.server.isEmpty || store.password.isEmpty
                    ? store.t('syncNotSet')
                    : '${store.t('syncConnected')}'
                        '${store.lastSyncText.isEmpty ? '' : ' · ${store.t('lastSync')} ${store.lastSyncText}'}',
                trailing: Icon(Icons.cloud_outlined, size: 28, color: p.faint),
                onTap: () => pushPage(context, const SyncPage()),
              ),
            ]),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: SectionLabel(store.t('content'))),
            CardBox(children: [
              SettingRow(
                title: 'NSFW',
                desc: asBool(s['nsfw'])
                    ? store.t('nsfwOn')
                    : store.t('nsfwOff'),
                trailing: GreenSwitch(
                    value: asBool(s['nsfw']), onChanged: _toggleNsfw),
              ),
              SettingRow(
                title: store.t('sources'),
                desc: store.t('sourcesEnabled', {'n': enabledCount}),
                onTap: () => pushPage(context, const SourcesPage()),
              ),
            ]),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: SectionLabel(store.t('appearance'))),
            CardBox(children: [
              SettingRow(
                title: store.t('language'),
                desc: langNames[store.langPref] ?? store.t('followSystem'),
                onTap: () => pushPage(context, const LanguagePage()),
              ),
              SettingRow(
                title: store.t('theme'),
                trailing: _seg<String>(
                  [
                    ('light', store.t('light')),
                    ('dark', store.t('dark')),
                    ('auto', store.t('followSystem')),
                  ],
                  asStr(s['theme']),
                  (v) {
                    s['theme'] = v;
                    store.data['settings'] = s;
                    store.changed();
                  },
                ),
              ),
              SettingRow(
                title: store.t('cols'),
                trailing: _seg<int>(
                  [(2, '2'), (3, '3'), (4, '4')],
                  asInt(s['cols']),
                  (v) {
                    s['cols'] = v;
                    store.data['settings'] = s;
                    store.changed();
                  },
                ),
              ),
              SettingRow(
                title: store.t('sort'),
                trailing: _seg<String>(
                  [
                    ('recent', store.t('recent')),
                    ('rating', store.t('ratingSort')),
                  ],
                  asStr(s['sort']),
                  (v) {
                    s['sort'] = v;
                    store.data['settings'] = s;
                    store.changed();
                  },
                ),
              ),
            ]),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: SectionLabel(store.t('backup'))),
            CardBox(children: [
              SettingRow(
                title: store.t('exportRec'),
                desc: store.t('exportDesc'),
                onTap: () async {
                  var ok = false;
                  try {
                    ok = await _channel.invokeMethod<bool>('exportFile', {
                          'name': 'asmr-export.json',
                          'content': const JsonEncoder.withIndent('  ')
                              .convert(serializeData(store.data, store.langPref)),
                        }) ??
                        false;
                  } catch (_) {}
                  if (context.mounted && ok) {
                    toast(context, store.t('syncDone'));
                  }
                },
              ),
              SettingRow(
                title: store.t('importRec'),
                desc: store.t('importDesc'),
                onTap: () async {
                  String? text;
                  try {
                    text = await _channel.invokeMethod<String>('importFile');
                  } catch (_) {}
                  if (text == null || text.isEmpty) return;
                  try {
                    final j = asJson(jsonDecode(text));
                    if (j['records'] is! List) throw Exception('shape');
                    store.data = mergeData(store.data, j);
                    store.changed();
                    if (context.mounted) toast(context, store.t('importDone'));
                  } catch (_) {
                    if (context.mounted) toast(context, store.t('badFile'));
                  }
                },
              ),
              SettingRow(
                title: store.t('clearAll'),
                danger: true,
                onTap: () async {
                  if (!await confirmDialog(context, store.t('clearConfirm'))) {
                    return;
                  }
                  final now = DateTime.now().millisecondsSinceEpoch;
                  final tomb = asJson(store.data['tombstones']);
                  for (final r in store.records) {
                    tomb[asStr(r['id'])] = now;
                  }
                  store.data['tombstones'] = tomb;
                  store.data['records'] = [];
                  store.data['categories'] = [];
                  store.changed();
                },
              ),
            ]),
            const SizedBox(height: 20),
            Center(
              child: Text(store.t('disclaimer'),
                  style: TextStyle(fontSize: 12, color: p.faint)),
            ),
            const SizedBox(height: 14),
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Text(store.t('versionLabel'),
                      style: TextStyle(fontSize: 12, color: p.faint)),
                ),
            ),
          ],
        );
      },
    );
  }
}

class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final s = store.settings;
        final sources = asJson(s['sources']);
        final order = asStrList(s['sourceOrder']);
        final ordered = <List<String>>[
          for (final name in order)
            kSources.firstWhere((x) => x[1] == name,
                orElse: () => ['', name]),
        ].where((x) => x[0].isNotEmpty).toList();

        void move(int i, int delta) {
          final j = i + delta;
          if (j < 0 || j >= ordered.length) return;
          final names = ordered.map((x) => x[1]).toList();
          final tmp = names[i];
          names[i] = names[j];
          names[j] = tmp;
          s['sourceOrder'] = names;
          store.data['settings'] = s;
          store.changed();
        }

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(store.t('sources'),
                style: TextStyle(fontSize: 17, color: p.ink)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 60),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(store.t('sourcesSub'),
                    style: TextStyle(fontSize: 12.5, color: p.faint)),
              ),
              const SizedBox(height: 14),
              CardBox(children: [
                for (var i = 0; i < ordered.length; i++)
                  SettingRow(
                    title: ordered[i][1],
                    desc: store.t('src_${ordered[i][0]}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => move(i, -1),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.keyboard_arrow_up,
                                size: 18, color: p.faint),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => move(i, 1),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.keyboard_arrow_down,
                                size: 18, color: p.faint),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GreenSwitch(
                          value: asBool(sources[ordered[i][0]]),
                          onChanged: (v) {
                            sources[ordered[i][0]] = v;
                            s['sources'] = sources;
                            store.data['settings'] = s;
                            store.changed();
                          },
                        ),
                      ],
                    ),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Text(store.t('sourcesNote'),
                    style: TextStyle(fontSize: 12, color: p.faint, height: 1.5)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class LanguagePage extends StatelessWidget {
  const LanguagePage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        final langs = <(String, String)>[
          ('system', store.t('followSystem')),
          ('zh-CN', '简体中文'),
          ('zh-TW', '繁體中文'),
          ('ja', '日本語'),
          ('en', 'English'),
        ];
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(store.t('language'),
                style: TextStyle(fontSize: 17, color: p.ink)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 60),
            children: [
              CardBox(children: [
                for (final (v, name) in langs)
                  SettingRow(
                    title: name,
                    trailing: store.langPref == v
                        ? const Icon(Icons.check, size: 19, color: _green)
                        : const SizedBox(width: 19),
                    onTap: () => store.setLang(v),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

// ---------- sync page ----------

class SyncPage extends StatefulWidget {
  const SyncPage({super.key});
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  late final _serverCtl = TextEditingController(text: store.server);
  late final _pwCtl = TextEditingController(text: store.password);
  final _oldCtl = TextEditingController();
  final _newCtl = TextEditingController();
  final _confirmCtl = TextEditingController();

  InputDecoration _deco(Pal p, String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: p.faint, fontSize: 14),
        filled: true,
        fillColor: p.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.faint),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = store.pal(context);
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(store.t('sync'),
                style: TextStyle(fontSize: 17, color: p.ink)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 60),
            children: [
              Text(store.t('syncBackupSub'),
                  style: TextStyle(fontSize: 12.5, color: p.faint)),
              SectionLabel(store.t('serverLabel')),
              TextField(
                controller: _serverCtl,
                decoration: _deco(p, 'example.com'),
                keyboardType: TextInputType.url,
                autocorrect: false,
              ),
              SectionLabel(store.t('syncPw')),
              TextField(
                controller: _pwCtl,
                decoration: _deco(p, store.t('syncPw')),
                obscureText: true,
                autocorrect: false,
              ),
              const SizedBox(height: 18),
              CardBox(children: [
                SettingRow(
                  title: store.t('autoSync'),
                  desc: store.t('autoSyncDesc'),
                  trailing: GreenSwitch(
                    value: store.autoSync,
                    onChanged: (v) {
                      final s = store.settings;
                      s['autoSync'] = v;
                      store.data['settings'] = s;
                      store.changed();
                    },
                  ),
                ),
                SettingRow(
                  title: store.t('lastSync'),
                  desc: store.lastSyncText.isEmpty
                      ? store.t('never')
                      : store.lastSyncText,
                  trailing: GestureDetector(
                    onTap: store.syncing
                        ? null
                        : () async {
                            store.setServerPassword(
                                _serverCtl.text, _pwCtl.text);
                            final err = await store.syncNow();
                            if (!context.mounted) return;
                            toast(
                                context,
                                err == null
                                    ? store.t('syncDone')
                                    : (store.lastSyncError.isEmpty
                                        ? store.t(err)
                                        : '${store.t(err)} (${store.lastSyncError})'));
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                          color: p.ink,
                          borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        store.syncing
                            ? store.t('syncing')
                            : store.t('syncNow'),
                        style: TextStyle(fontSize: 13, color: p.bg),
                      ),
                    ),
                  ),
                ),
              ]),
              SectionLabel(store.t('changePw')),
              TextField(
                controller: _oldCtl,
                decoration: _deco(p, store.t('oldPw')),
                obscureText: true,
                autocorrect: false,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _newCtl,
                decoration: _deco(p, store.t('newPw')),
                obscureText: true,
                autocorrect: false,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _confirmCtl,
                decoration: _deco(p, store.t('confirmPw')),
                obscureText: true,
                autocorrect: false,
              ),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: () async {
                  if (_newCtl.text.length < 6) {
                    toast(context, store.t('pwTooShort'));
                    return;
                  }
                  if (_newCtl.text != _confirmCtl.text) {
                    toast(context, store.t('pwMismatch'));
                    return;
                  }
                  store.setServerPassword(_serverCtl.text, store.password);
                  final err =
                      await store.changePassword(_oldCtl.text, _newCtl.text);
                  if (!context.mounted) return;
                  if (err == null) {
                    _pwCtl.text = _newCtl.text;
                    _oldCtl.clear();
                    _newCtl.clear();
                    _confirmCtl.clear();
                    toast(context, store.t('pwChanged'));
                  } else {
                    toast(context, store.t(err));
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: p.card,
                    border: Border.all(color: p.line),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: Text(store.t('changePw'),
                        style: TextStyle(fontSize: 14.5, color: p.ink)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
