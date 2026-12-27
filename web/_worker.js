// 听羽网页版后端（Pages 高级模式 _worker.js）：静态页 + 同步接口 + DLsite 搜索代理。（Cloudflare Worker / Pages 高级模式 _worker.js 通用版）
// 个人数据同步专用，不是代理服务。无预填地址、无默认密码。
//
// 部署前准备：
// 1. 创建一个 KV 命名空间，绑定到本 Worker，绑定名必须是 DATA。
// 2. 设置环境变量（Secret）SYNC_PASSWORD = 你自己的同步密码（至少 6 位）。
//    首次用该密码登录后，可在 App 里改密码；新密码只存 SHA-256 哈希在 KV。
// 详细步骤见同目录 README.md。
//
// 接口：
//   GET  /api/asmr-data  校验密码头，返回 KV 里的数据 JSON
//   PUT  /api/asmr-data  校验密码头，把请求体 JSON 存入 KV
//   POST /api/password   校验旧密码，更新密码哈希
// 密码头二选一：X-Sync-Password / Authorization: Bearer <密码>
// 无密码或错密码返回 401。

async function sha256Hex(s) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function requestPassword(request) {
  const auth = request.headers.get("Authorization") || "";
  return (
    request.headers.get("X-Sync-Password") ||
    (auth.startsWith("Bearer ") ? auth.slice(7) : "")
  );
}

async function passwordOk(env, pw) {
  if (!pw) return false;
  const storedHash = await env.DATA.get("auth:hash");
  if (storedHash) return (await sha256Hex(pw)) === storedHash;
  // 还没改过密码时，用部署时设置的 SYNC_PASSWORD。
  return !!env.SYNC_PASSWORD && pw === env.SYNC_PASSWORD;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/password") {
      if (request.method !== "POST") return json({ error: "method" }, 405);
      let body;
      try {
        body = await request.json();
      } catch {
        return json({ error: "bad json" }, 400);
      }
      const current =
        requestPassword(request) ||
        (typeof body.currentPassword === "string" ? body.currentPassword : "");
      if (!(await passwordOk(env, current))) return json({ error: "unauthorized" }, 401);
      const next = typeof body.newPassword === "string" ? body.newPassword : "";
      if (next.length < 6) return json({ error: "password too short" }, 400);
      await env.DATA.put("auth:hash", await sha256Hex(next));
      return json({ ok: true });
    }

    if (url.pathname === "/api/asmr-data") {
      if (!(await passwordOk(env, requestPassword(request)))) {
        return json({ error: "unauthorized" }, 401);
      }
      if (request.method === "GET") {
        const raw = await env.DATA.get("asmr-data");
        return new Response(
          raw ||
            JSON.stringify({ records: [], categories: [], settings: {}, tombstones: {}, updatedAt: 0 }),
          { headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } }
        );
      }
      if (request.method === "PUT") {
        const body = await request.text();
        let parsed;
        try {
          parsed = JSON.parse(body);
        } catch {
          return json({ error: "bad json" }, 400);
        }
        if (!Array.isArray(parsed.records)) return json({ error: "bad shape" }, 400);
        await env.DATA.put("asmr-data", body);
        return json({ ok: true, updatedAt: parsed.updatedAt || Date.now() });
      }
      return json({ error: "method" }, 405);
    }

    if (url.pathname === "/api/dlsite") {
      const pw = requestPassword(request);
      if (!(await passwordOk(env, pw))) return json({ error: "unauthorized" }, 401);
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
    // Pages 高级模式：其余路径交给静态资源；纯 Worker 部署没有 ASSETS 时返回 404。
    if (env.ASSETS) return env.ASSETS.fetch(request);
    return json({ error: "not found" }, 404);
  },
};
