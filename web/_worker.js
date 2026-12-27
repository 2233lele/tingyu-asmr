// 听羽网页版后端（Pages 高级模式 _worker.js）：静态页 + 同步接口 + DLsite 搜索代理。
// 个人数据同步专用。无预填地址、无默认密码。
// 安全：PBKDF2 加盐哈希、恒定时间比较、失败限流锁定、新密码至少 12 位。
// 部署：D1 绑定名 DB（推荐），Secret SYNC_PASSWORD=<初始密码>。
//       也兼容旧 KV 绑定 DATA（旧数据会自动搬进 D1）。

const MIN_PASSWORD = 12;          // 新密码最少 12 位（建议 16 位以上随机）
const MAX_PASSWORD = 128;
const MAX_BODY = 5 * 1024 * 1024; // PUT 数据上限 5MB
const PBKDF2_ITER = 100000;
// 失败限流（单实例内存，尽力而为；另建议在 Cloudflare 开 WAF 限速规则）
const RL_MAX_FAILS = 8;           // 10 分钟内失败 8 次
const RL_WINDOW_MS = 10 * 60 * 1000;
const RL_LOCK_MS = 15 * 60 * 1000; // 锁定 15 分钟
const rlMap = new Map();

function clientIp(request) {
  return request.headers.get("CF-Connecting-IP") || "unknown";
}
function rlCheck(ip) {
  const e = rlMap.get(ip);
  if (!e) return 0;
  const now = Date.now();
  if (e.lockUntil > now) return Math.ceil((e.lockUntil - now) / 1000);
  if (now - e.windowStart > RL_WINDOW_MS) rlMap.delete(ip);
  return 0;
}
function rlFail(ip) {
  const now = Date.now();
  let e = rlMap.get(ip);
  if (!e || now - e.windowStart > RL_WINDOW_MS) e = { fails: 0, windowStart: now, lockUntil: 0 };
  e.fails += 1;
  if (e.fails >= RL_MAX_FAILS) e.lockUntil = now + RL_LOCK_MS;
  rlMap.set(ip, e);
  if (rlMap.size > 10000) rlMap.clear(); // 防内存膨胀
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// 恒定时间比较：先哈希成等长字节，再逐字节异或累加，不提前返回
async function timingSafeEqual(a, b) {
  const enc = new TextEncoder();
  const [ha, hb] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(String(a))),
    crypto.subtle.digest("SHA-256", enc.encode(String(b))),
  ]);
  const va = new Uint8Array(ha), vb = new Uint8Array(hb);
  let diff = 0;
  for (let i = 0; i < va.length; i++) diff |= va[i] ^ vb[i];
  return diff === 0;
}

async function sha256Hex(s) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const b64 = (bytes) => btoa(String.fromCharCode(...bytes));
const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

async function pbkdf2Hash(pw) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(pw), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: PBKDF2_ITER }, key, 256);
  return `pbkdf2$${PBKDF2_ITER}$${b64(salt)}$${b64(new Uint8Array(bits))}`;
}
async function pbkdf2Verify(pw, stored) {
  const parts = stored.split("$");
  if (parts.length !== 4) return false;
  const iter = parseInt(parts[1], 10);
  if (!iter || iter < 10000 || iter > 1000000) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(pw), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt: unb64(parts[2]), iterations: iter }, key, 256);
  return timingSafeEqual(b64(new Uint8Array(bits)), parts[3]);
}

function json(obj, status = 200, extra = {}) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store",
               "X-Content-Type-Options": "nosniff", ...extra },
  });
}

// 存储：优先 D1（env.DB，免费版每天 10 万行写入），KV 只作兜底。
// KV 免费版每天只能写 1000 次，同步频繁时会写满报 500，所以迁 D1。
// 旧 KV 里的数据会在首次读取时自动搬进 D1，之后只读写 D1。
let _tableReady = null;
function ensureTable(env) {
  if (!env.DB) return Promise.resolve();
  if (!_tableReady) {
    _tableReady = env.DB.prepare(
      "CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at INTEGER NOT NULL DEFAULT 0)"
    ).run().catch((e) => { _tableReady = null; throw e; });
  }
  return _tableReady;
}
async function storeGet(env, kvName, key) {
  if (env.DB) {
    await ensureTable(env);
    const row = await env.DB.prepare("SELECT value FROM kv WHERE key = ?").bind(key).first();
    if (row) return row.value;
    const kv = env[kvName];
    if (kv) {
      const old = await kv.get(key);
      if (old != null) {
        try { await storePut(env, kvName, key, old); } catch {}
        return old;
      }
    }
    return null;
  }
  const kv = env[kvName];
  return kv ? kv.get(key) : null;
}
async function storePut(env, kvName, key, value) {
  if (env.DB) {
    await ensureTable(env);
    await env.DB.prepare(
      "INSERT INTO kv (key, value, updated_at) VALUES (?, ?, ?) " +
      "ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at"
    ).bind(key, value, Date.now()).run();
    return;
  }
  await env[kvName].put(key, value);
}

function requestPassword(request) {
  const auth = request.headers.get("Authorization") || "";
  const pw = request.headers.get("X-Sync-Password") ||
    request.headers.get("X-GalLog-Password") ||
    (auth.startsWith("Bearer ") ? auth.slice(7) : "");
  return pw.length <= MAX_PASSWORD ? pw : "";
}

// 返回 "ok" | "bad" | "locked:<秒>"
async function authGate(request, env, pw) {
  const ip = clientIp(request);
  const wait = rlCheck(ip);
  if (wait > 0) return `locked:${wait}`;
  let ok = false;
  const stored = await storeGet(env, "DATA", "auth:hash");
  if (pw && stored && stored.startsWith("pbkdf2$")) ok = await pbkdf2Verify(pw, stored);
  else if (pw && stored) ok = await timingSafeEqual(await sha256Hex(pw), stored); // 旧版哈希兼容
  else if (pw && env.SYNC_PASSWORD) ok = await timingSafeEqual(pw, env.SYNC_PASSWORD);
  else await timingSafeEqual(pw || "", "dummy-password-for-timing"); // 抹平时序
  if (ok) {
    rlMap.delete(ip);
    // 旧版 SHA-256 哈希或初始密码：成功后自动升级为 PBKDF2 加盐哈希
    if (!stored || !stored.startsWith("pbkdf2$")) {
      try { await storePut(env, "DATA", "auth:hash", await pbkdf2Hash(pw)); } catch {}
    }
    return "ok";
  }
  rlFail(ip);
  await sleep(600); // 失败延迟，拖慢爆破
  return "bad";
}
function authFail(gate) {
  if (gate.startsWith("locked:"))
    return json({ error: "too many attempts" }, 429, { "Retry-After": gate.slice(7) });
  return json({ error: "unauthorized" }, 401);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const pathname = url.pathname.replace(/\/+$/, "") || "/";

    if (pathname === "/api/password") {
      if (request.method !== "POST") return json({ error: "method" }, 405);
      let body;
      try { body = await request.json(); } catch { return json({ error: "bad json" }, 400); }
      const current = requestPassword(request) ||
        (typeof body.currentPassword === "string" ? body.currentPassword.slice(0, MAX_PASSWORD) : "");
      const gate = await authGate(request, env, current);
      if (gate !== "ok") return authFail(gate);
      const next = typeof body.newPassword === "string" ? body.newPassword : "";
      if (next.length < MIN_PASSWORD || next.length > MAX_PASSWORD)
        return json({ error: "password too short" }, 400);
      await storePut(env, "DATA", "auth:hash", await pbkdf2Hash(next));
      return json({ ok: true });
    }

    if (pathname === "/api/asmr-data") {
      const gate = await authGate(request, env, requestPassword(request));
      if (gate !== "ok") return authFail(gate);
      if (request.method === "GET") {
        const raw = await storeGet(env, "DATA", "asmr-data");
        return new Response(
          raw || JSON.stringify({ records: [], categories: [], settings: {}, tombstones: {}, updatedAt: 0 }),
          { headers: { "Content-Type": "application/json", "Cache-Control": "no-store",
                       "X-Content-Type-Options": "nosniff" } });
      }
      if (request.method === "PUT") {
        const len = parseInt(request.headers.get("Content-Length") || "0", 10);
        if (len > MAX_BODY) return json({ error: "too large" }, 413);
        const body = await request.text();
        if (body.length > MAX_BODY) return json({ error: "too large" }, 413);
        let parsed;
        try { parsed = JSON.parse(body); } catch { return json({ error: "bad json" }, 400); }
        if (!parsed || !Array.isArray(parsed.records)) return json({ error: "bad shape" }, 400);
        // Skip the KV write when content is unchanged (ignoring updatedAt):
        // free-tier KV allows only 1000 writes/day.
        const existing = await storeGet(env, "DATA", "asmr-data");
        if (existing) {
          try {
            const prev = JSON.parse(existing);
            const core = d => JSON.stringify({ records: d.records, categories: d.categories, settings: d.settings, tombstones: d.tombstones });
            if (core(prev) === core(parsed))
              return json({ ok: true, skipped: true, updatedAt: prev.updatedAt || parsed.updatedAt || Date.now() });
          } catch {}
        }
        await storePut(env, "DATA", "asmr-data", body);
        return json({ ok: true, updatedAt: parsed.updatedAt || Date.now() });
      }
      return json({ error: "method" }, 405);
    }

    if (pathname === "/api/dlsite") {
      const gate = await authGate(request, env, requestPassword(request));
      if (gate !== "ok") return authFail(gate);
      const code = (url.searchParams.get("code") || "").toUpperCase();
      const kw = url.searchParams.get("kw") || "";
      const headers = { "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126 Safari/537.36", "Accept-Language": "ja,zh-CN;q=0.8", "Cookie": "adultchecked=1; locale=ja-jp" };
      if (/^(RJ|VJ|BJ)\d{6,8}$/.test(code)) {
        const [ajax, prod, page, asmr] = await Promise.allSettled([
          fetch(`https://www.dlsite.com/maniax/product/info/ajax?product_id=${code}`, { headers }).then(r => r.json()).catch(() => ({})),
          fetch(`https://www.dlsite.com/maniax/api/=/product.json?workno=${code}`, { headers }).then(r => r.json()).catch(() => []),
          fetch(`https://www.dlsite.com/maniax/work/=/product_id/${code}.html`, { headers }).then(r => r.text()).catch(() => ""),
          fetch(`https://api.asmr-300.com/api/workInfo/${code}`, { headers }).then(r => r.json()).catch(() => ({})),
        ]);
        return json({ ajax: ajax.status === "fulfilled" ? ajax.value : {}, prod: prod.status === "fulfilled" ? prod.value : [], page: page.status === "fulfilled" && page.value.includes("work_outline") ? page.value : "", vas: asmr.status === "fulfilled" && Array.isArray(asmr.value.vas) ? asmr.value.vas.map(v => v && v.name).filter(Boolean) : [], editions: asmr.status === "fulfilled" && Array.isArray(asmr.value.language_editions) ? asmr.value.language_editions.map(e => ({ lang: e.lang, workno: e.workno })) : [], otherEditions: asmr.status === "fulfilled" && Array.isArray(asmr.value.other_language_editions_in_db) ? asmr.value.other_language_editions_in_db.map(e => ({ lang: e.lang, title: e.title })) : [] });
      }
      if (kw) {
        const res = await fetch(`https://www.dlsite.com/maniax/fsr/=/keyword/${encodeURIComponent(kw)}`, { headers }).catch(() => null);
        const html = res ? await res.text().catch(() => "") : "";
        const codes = [...new Set([...html.matchAll(/product_id\/((?:RJ|VJ|BJ)\d+)/g)].map(m => m[1]))].slice(0, 24);
        return json({ codes });
      }
      return json({ error: "bad request" }, 400);
    }

    if (env.ASSETS) return env.ASSETS.fetch(request);
    return json({ error: "not found" }, 404);
  },
};
