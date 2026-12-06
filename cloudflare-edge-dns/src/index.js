const CLOUDFLARE_API = "https://api.cloudflare.com/client/v4";
const encoder = new TextEncoder();

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function respond(body, status, type, headers) {
  return new Response(body, {
    status,
    headers: {
      "Content-Type": type,
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
      "X-Frame-Options": "DENY",
      ...headers,
    },
  });
}

function json(body, status = 200, headers) {
  return respond(JSON.stringify(body), status, "application/json; charset=utf-8", headers);
}

function configuration(env) {
  const name = env.DNS_RECORD_NAME?.trim().toLowerCase();
  const zoneId = env.CF_ZONE_ID?.trim();
  const token = env.CF_API_TOKEN?.trim();
  const password = env.ADMIN_PASSWORD;
  const ttl = Number(env.DNS_TTL ?? 60);
  const hostPattern = /^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/;

  if (!name || !hostPattern.test(name) || !Number.isInteger(ttl) || ttl < 60 || ttl > 86400) {
    throw new HttpError(503, "请检查 Worker 的 DNS_RECORD_NAME 和 DNS_TTL。");
  }
  if (!zoneId || !/^[a-f0-9]{32}$/i.test(zoneId) || !token || !password || !/^[!-~]{24,}$/.test(password)) {
    throw new HttpError(503, "请配置 CF_ZONE_ID、CF_API_TOKEN 和至少 24 位的 ADMIN_PASSWORD。");
  }
  return { name, zoneId, token, password, ttl };
}

async function authorized(request, password) {
  const encoded = request.headers.get("Authorization")?.match(/^Basic ([A-Za-z0-9+/]+=*)$/i)?.[1];
  if (!encoded) return false;

  let supplied;
  try {
    supplied = atob(encoded);
  } catch {
    return false;
  }
  const [actual, expected] = await Promise.all(
    [supplied, `admin:${password}`].map(async (value) =>
      new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))),
    ),
  );
  let difference = 0;
  for (let i = 0; i < expected.length; i++) difference |= actual[i] ^ expected[i];
  return difference === 0;
}

function parseIp(value) {
  if (typeof value !== "string") return null;
  const input = value.trim();
  if (input.includes(":")) {
    const address = input.startsWith("[") && input.endsWith("]") ? input.slice(1, -1) : input;
    if (!/^[a-f0-9:.]{2,45}$/i.test(address)) return null;
    try {
      return { type: "AAAA", address: new URL(`http://[${address}]/`).hostname.slice(1, -1) };
    } catch {
      return null;
    }
  }

  const parts = input.split(".");
  if (parts.length !== 4 || parts.some((part) => !/^(?:0|[1-9][0-9]{0,2})$/.test(part) || Number(part) > 255)) {
    return null;
  }
  return { type: "A", address: input };
}

async function cloudflare(config, suffix, method = "GET", body) {
  let response;
  let data;
  try {
    response = await fetch(`${CLOUDFLARE_API}/zones/${config.zoneId}/dns_records${suffix}`, {
      method,
      headers: {
        "Authorization": `Bearer ${config.token}`,
        "Content-Type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      redirect: "error",
      signal: AbortSignal.timeout(12_000),
    });
    data = await response.json();
  } catch {
    throw new HttpError(502, "无法读取 Cloudflare DNS API 的响应，请稍后刷新当前记录。");
  }
  if (!response.ok || data?.success !== true) {
    const code = data?.errors?.[0]?.code;
    const detail = Number.isInteger(code) ? `（Cloudflare 错误 ${code}）` : "";
    throw new HttpError(502, `Cloudflare DNS 请求失败${detail}，请查看 Zone ID 和 DNS 编辑权限，或刷新记录确认结果。`);
  }
  return data;
}

async function readRecord(config) {
  const query = new URLSearchParams({ "name.exact": config.name, "per_page": "100" });
  const data = await cloudflare(config, `?${query}`);
  if (!Array.isArray(data.result)) throw new HttpError(502, "Cloudflare 返回的 DNS 记录格式有误。");
  if (Number(data.result_info?.total_pages) > 1) {
    throw new HttpError(409, "这个名称下的记录过多，请在 Cloudflare DNS 中检查。");
  }
  const records = data.result.filter((record) => record?.name?.toLowerCase() === config.name);
  if (records.some((record) => record.type === "CNAME")) {
    throw new HttpError(409, "当前是 CNAME 记录，请在 Cloudflare DNS 中确认用途，再配置一条仅 DNS 的 A 或 AAAA 记录。");
  }
  const addresses = records.filter((record) => record.type === "A" || record.type === "AAAA");
  if (addresses.length === 0) {
    throw new HttpError(409, "请先在 Cloudflare DNS 中创建一条仅 DNS 的 A 或 AAAA 记录。");
  }
  if (addresses.length !== 1) {
    throw new HttpError(409, "当前有多条地址记录，请在 Cloudflare DNS 中确认并保留一条。");
  }
  if (addresses[0].proxied !== false) {
    throw new HttpError(409, "当前记录已启用 Cloudflare 代理，请将它切换为仅 DNS（灰云）。");
  }
  return addresses[0];
}

function describe(record, name) {
  const parsed = parseIp(record?.content);
  if (!parsed || parsed.type !== record.type || !Number.isInteger(record.ttl) || record.proxied !== false) {
    throw new HttpError(502, "Cloudflare 返回的地址记录格式有误，请刷新后确认当前记录。");
  }
  return { name, address: parsed.address, type: parsed.type, ttl: record.ttl };
}

async function updateRecord(request, config) {
  const origin = new URL(request.url).origin;
  if (request.headers.get("Origin") !== origin) {
    throw new HttpError(403, "请从 Worker 管理页提交更改。");
  }
  if (request.headers.get("Content-Type")?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new HttpError(415, "请求必须使用 JSON。");
  }

  if (Number(request.headers.get("Content-Length")) > 512) {
    throw new HttpError(413, "请求内容过长。");
  }
  const text = await request.text();
  if (text.length > 512) throw new HttpError(413, "请求内容过长。");
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    throw new HttpError(400, "无法读取提交的内容。");
  }
  const desired = parseIp(body?.address);
  if (!desired) throw new HttpError(400, "请输入单个 IPv4 或 IPv6 地址。");

  const current = await readRecord(config);
  const before = describe(current, config.name);
  if (before.address === desired.address && before.ttl === config.ttl) return before;
  if (typeof current.id !== "string" || !/^[a-f0-9]{32}$/i.test(current.id)) {
    throw new HttpError(502, "Cloudflare 返回的记录 ID 格式有误。");
  }
  const record = {
    type: desired.type,
    name: config.name,
    content: desired.address,
    ttl: config.ttl,
    proxied: false,
  };

  if (current.type === desired.type) {
    const result = await cloudflare(config, `/${current.id}`, "PATCH", record);
    return describe(result.result, config.name);
  }

  // The batch deletes the old address and creates its replacement in one database transaction.
  const result = await cloudflare(config, "/batch", "POST", {
    deletes: [{ id: current.id }],
    posts: [record],
  });
  return describe(result.result?.posts?.[0], config.name);
}

function page() {
  const nonce = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(18))));
  return respond(HTML.replaceAll("__NONCE__", nonce), 200, "text/html; charset=utf-8", {
    "Content-Security-Policy": `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
  });
}

export default {
  async fetch(request, env) {
    try {
      const config = configuration(env);
      if (!(await authorized(request, config.password))) {
        return respond("请使用管理员凭据登录。", 401, "text/plain; charset=utf-8", {
          "WWW-Authenticate": 'Basic realm="Edge DNS", charset="UTF-8"',
        });
      }

      const path = new URL(request.url).pathname;
      if (path === "/" && request.method === "GET") return page();
      if (path === "/api/dns" && request.method === "GET") {
        return json(describe(await readRecord(config), config.name));
      }
      if (path === "/api/dns" && request.method === "POST") {
        return json(await updateRecord(request, config));
      }
      if (path === "/" || path === "/api/dns") {
        return json({ error: "请求方法不受支持。" }, 405, { Allow: path === "/" ? "GET" : "GET, POST" });
      }
      return json({ error: "页面不存在。" }, 404);
    } catch (error) {
      if (error instanceof HttpError) return json({ error: error.message }, error.status);
      return json({ error: "Worker 处理请求时遇到错误，请刷新后重试。" }, 500);
    }
  },
};

const HTML = `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>优选 IP 设置</title>
  <style nonce="__NONCE__">
    :root { color-scheme: light dark; font: 16px/1.6 system-ui, sans-serif; }
    * { box-sizing: border-box; }
    body { margin: 0; background: #eef3f9; color: #162234; }
    main { width: min(37rem, calc(100% - 2rem)); margin: clamp(2rem, 11vh, 7rem) auto; }
    h1 { margin: 0 0 1.25rem; line-height: 1.2; font-size: clamp(1.7rem, 5vw, 2.15rem); }
    .panel { background: #fff; border: 1px solid #cdd9e7; border-radius: 16px; padding: clamp(1rem, 5vw, 2rem); }
    dl { display: grid; grid-template-columns: 6.25rem 1fr; gap: .5rem .75rem; margin: 0 0 1.5rem; }
    dd { margin: 0; overflow-wrap: anywhere; }
    dt, small { color: #42566f; }
    code, input { font-family: ui-monospace, monospace; }
    label { display: block; font-weight: 650; margin-bottom: .35rem; }
    input { display: block; width: 100%; padding: .75rem; font-size: 1rem; color: inherit; background: transparent; border: 1px solid #8799b0; border-radius: 8px; }
    .actions { display: flex; flex-wrap: wrap; gap: .65rem; margin-top: 1rem; }
    button { border: 1px solid transparent; border-radius: 8px; cursor: pointer; padding: .55rem 1rem; font: inherit; font-weight: 650; }
    button[type=submit] { color: #fff; background: #17479d; }
    button[type=button] { color: inherit; background: transparent; border-color: #8799b0; }
    button:disabled { opacity: .5; cursor: default; }
    :focus-visible { outline: 3px solid #4c8df6; outline-offset: 2px; }
    #status { min-height: 1.6em; margin: 1rem 0 0; }
    #status[data-error] { color: #a22a19; }
    @media (prefers-color-scheme: dark) {
      body { background: #101824; color: #eaf0fa; }
      .panel { background: #182437; border-color: #44566e; }
      dt, small { color: #c1cfe2; }
      #status[data-error] { color: #ffa696; }
    }
  </style>
</head>
<body>
  <main>
    <h1>优选 IP 设置</h1>
    <section class="panel" aria-label="DNS 记录">
      <dl>
        <dt>域名</dt><dd><code id="name">—</code></dd>
        <dt>当前地址</dt><dd><code id="current">—</code></dd>
        <dt>记录 / TTL</dt><dd id="record">—</dd>
      </dl>
      <form id="form">
        <label for="address">新的 IPv4 或 IPv6 地址</label>
        <input id="address" maxlength="47" autocomplete="off" autocapitalize="off" spellcheck="false" required>
        <div class="actions">
          <button id="save" type="submit" disabled>保存到 DNS</button>
          <button id="reload" type="button">刷新记录</button>
        </div>
      </form>
      <p id="status" role="status">正在读取当前记录…</p>
      <small>记录使用仅 DNS 模式，已有 DNS 缓存可能暂时保留旧地址。</small>
    </section>
  </main>
  <script nonce="__NONCE__">
    const byId = (id) => document.getElementById(id);
    const address = byId("address"), save = byId("save"), reload = byId("reload"), status = byId("status");
    let ready = false;

    async function sync(newAddress) {
      save.disabled = reload.disabled = address.disabled = true;
      status.removeAttribute("data-error");
      status.textContent = newAddress === undefined ? "正在读取当前记录…" : "正在保存…";
      try {
        const options = newAddress === undefined ? {} : {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ address: newAddress }),
        };
        const response = await fetch("/api/dns", options);
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || "无法完成请求。");
        byId("name").textContent = data.name;
        byId("current").textContent = data.address;
        byId("record").textContent = data.type + " / " + (data.ttl === 1 ? "自动" : data.ttl + " 秒");
        address.value = data.address;
        ready = true;
        status.textContent = newAddress === undefined ? "" : "已保存到 Cloudflare DNS。";
      } catch (error) {
        if (newAddress === undefined) ready = false;
        status.setAttribute("data-error", "");
        status.textContent = error.message;
      } finally {
        save.disabled = !ready;
        reload.disabled = address.disabled = false;
      }
    }

    byId("form").addEventListener("submit", (event) => {
      event.preventDefault();
      if (!save.disabled) sync(address.value.trim());
    });
    reload.addEventListener("click", () => sync());
    sync();
  </script>
</body>
</html>`;
