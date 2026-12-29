// AI assisted with Claude
// Course LLM proxy for the CSCI E-96 homework websites.
// The OpenRouter key never leaves this Worker. Students authenticate with a
// personal access code; every call is capped, logged (no prompt text) and
// returned with an Ed25519 signed usage record that the R grader verifies.

import { DEFAULT_SETTINGS, MODELS, APPS } from "./config.js";

const CODE_ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"; // no 0/O, 1/I/L
const enc = new TextEncoder();

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const cors = corsHeaders(request, env);
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: cors });
    }
    try {
      const res = await route(request, env, ctx, url, cors);
      return withHeaders(res, cors);
    } catch (err) {
      // Never echo internals; log only the message.
      console.log("unhandled", String(err && err.message));
      return withHeaders(json({ error: "server_error", message: "Something went wrong. Try again." }, 500), cors);
    }
  }
};

async function route(request, env, ctx, url, cors) {
  const p = url.pathname;
  if (p === "/api/health") return json({ ok: true });
  if (p === "/api/pubkey" && request.method === "GET") return pubkey(env);
  if (p === "/api/models" && request.method === "GET") return listModels(url);
  if (p === "/api/me" && request.method === "GET") return me(request, env);
  if (p === "/api/chat" && request.method === "POST") return chat(request, env, ctx, cors);
  if (p.startsWith("/api/admin/")) return admin(request, env, url);
  return json({ error: "not_found" }, 404);
}

// ---------- helpers ----------

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status: status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" }
  });
}

function withHeaders(res, extra) {
  const h = new Headers(res.headers);
  for (const [k, v] of Object.entries(extra)) h.set(k, v);
  return new Response(res.body, { status: res.status, headers: h });
}

function corsHeaders(request, env) {
  const origin = request.headers.get("Origin") || "";
  const allowed = String(env.ALLOWED_ORIGINS || "").split(",").map(s => s.trim()).filter(Boolean);
  let ok = allowed.includes(origin);
  if (!ok && env.ALLOW_LOCALHOST === "1" && /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) ok = true;
  const h = {
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Authorization, Content-Type, X-DMB-App, X-DMB-Assignment, X-DMB-Version, X-OpenRouter-Key",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin"
  };
  if (ok) h["Access-Control-Allow-Origin"] = origin;
  return h;
}

async function sha256Hex(text) {
  const buf = await crypto.subtle.digest("SHA-256", enc.encode(text));
  return [...new Uint8Array(buf)].map(b => b.toString(16).padStart(2, "0")).join("");
}

function b64(bytes) {
  let s = "";
  const arr = new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) s += String.fromCharCode(arr[i]);
  return btoa(s);
}

function nowIso() { return new Date().toISOString(); }
function today() { return nowIso().slice(0, 10); }

function normalizeCode(code) {
  return String(code || "").toUpperCase().replace(/[^0-9A-Z]/g, "");
}

async function hashCode(env, code) {
  return sha256Hex(String(env.CODE_PEPPER || "") + ":" + normalizeCode(code));
}

function newCode() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  let out = "";
  for (let i = 0; i < 16; i++) {
    out += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
    if (i % 4 === 3 && i < 15) out += "-";
  }
  return out;
}

function safeEqual(a, b) {
  a = String(a || ""); b = String(b || "");
  if (a.length !== b.length || a.length === 0) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function bearer(request) {
  const h = request.headers.get("Authorization") || "";
  return h.startsWith("Bearer ") ? h.slice(7).trim() : "";
}

async function getSettings(env) {
  const s = { ...DEFAULT_SETTINGS };
  const rows = await env.DB.prepare("SELECT key, value FROM settings").all();
  for (const r of rows.results || []) s[r.key] = r.value;
  return s;
}

function appModels(appId) {
  const cfg = APPS[appId] || APPS["default"];
  return cfg.models.filter(m => MODELS[m]);
}

// ---------- auth and limits ----------

async function authStudent(request, env) {
  const code = bearer(request);
  if (!code) return { error: "no_code" };
  const h = await hashCode(env, code);
  const st = await env.DB.prepare("SELECT * FROM students WHERE code_hash = ?").bind(h).first();
  if (!st) return { error: "bad_code" };
  return { student: st };
}

async function spend(env, studentId) {
  const d = today();
  const row = await env.DB.prepare(
    "SELECT COALESCE(SUM(CASE WHEN day = ? AND key_mode = 'class' THEN cost_usd END),0) AS today, " +
    "COALESCE(SUM(CASE WHEN key_mode = 'class' THEN cost_usd END),0) AS term, " +
    "COALESCE(SUM(CASE WHEN key_mode = 'own' THEN cost_usd END),0) AS own_term, " +
    "COALESCE(SUM(CASE WHEN ts >= ? THEN 1 END),0) AS last_min FROM usage WHERE student_id = ?"
  ).bind(d, new Date(Date.now() - 60000).toISOString(), studentId).first();
  return row;
}

async function classSpend(env) {
  const row = await env.DB.prepare(
    "SELECT COALESCE(SUM(CASE WHEN day = ? THEN cost_usd END),0) AS today, COALESCE(SUM(cost_usd),0) AS term FROM usage WHERE key_mode = 'class'"
  ).bind(today()).first();
  return row;
}

function capsFor(student, s) {
  return {
    daily: student.daily_cap_usd != null ? Number(student.daily_cap_usd) : Number(s.student_daily_cap_usd),
    term: student.term_cap_usd != null ? Number(student.term_cap_usd) : Number(s.student_term_cap_usd)
  };
}

const MESSAGES = {
  no_code: "Enter your class access code.",
  bad_code: "That access code was not recognized. Check it in Canvas.",
  suspended: "Your access code is paused. Contact the instructor.",
  revoked: "Your access code was replaced. Get the new one from Canvas.",
  expired: "Access codes for this term have expired.",
  kill_switch: "The course AI service is paused by the instructor. Try again later.",
  student_daily_cap: "You reached today's usage limit. It resets at midnight UTC.",
  student_term_cap: "You reached your usage limit for the term. Contact the instructor.",
  class_daily_cap: "The class reached today's usage limit. Try again tomorrow.",
  class_term_cap: "The class budget for the term is used up. Contact the instructor.",
  rate_limit: "Too many requests in the last minute. Wait a moment and try again.",
  model_not_allowed: "That model is not available for this assignment.",
  too_large: "The request is too large."
};

function denied(reason, status = 403) {
  return json({ error: reason, message: MESSAGES[reason] || reason }, status);
}

async function checkAccess(env, st, s, ownKey) {
  if (st.status === "suspended") return "suspended";
  if (st.status === "revoked") return "revoked";
  const exp = st.expires_at || s.term_end;
  if (exp && today() >= exp) return "expired";
  const privileged = st.role === "instructor";
  const mine = await spend(env, st.student_id);
  if (ownKey) {
    // The student's own key pays: only identity and the rate limit apply.
    if (!privileged && mine.last_min >= Number(s.requests_per_minute)) return "rate_limit";
    return null;
  }
  if (s.kill_switch === "1" && !privileged) return "kill_switch";
  if (!privileged) {
    const caps = capsFor(st, s);
    if (mine.last_min >= Number(s.requests_per_minute)) return "rate_limit";
    if (mine.today >= caps.daily) return "student_daily_cap";
    if (mine.term >= caps.term) return "student_term_cap";
  }
  const cls = await classSpend(env);
  if (cls.today >= Number(s.class_daily_cap_usd)) return "class_daily_cap";
  if (cls.term >= Number(s.class_term_cap_usd)) return "class_term_cap";
  return null;
}

// ---------- public endpoints ----------

async function pubkey(env) {
  const jwk = JSON.parse(env.SIGNING_PRIVATE_KEY || "{}");
  return json({ alg: "Ed25519", kid: env.SIGNING_KID || "k1", x: jwk.x || null, encoding: "base64url raw 32 byte public key" });
}

function listModels(url) {
  const appId = url.searchParams.get("app") || "default";
  const list = appModels(appId).map(id => ({ id: id, ...MODELS[id] }));
  return json({ app: appId, models: list });
}

async function me(request, env) {
  const a = await authStudent(request, env);
  if (a.error) return denied(a.error, 401);
  const st = a.student;
  const s = await getSettings(env);
  const mine = await spend(env, st.student_id);
  const caps = capsFor(st, s);
  return json({
    student_id: st.student_id, name: st.name, role: st.role, status: st.status,
    spent_today_usd: round6(mine.today), spent_term_usd: round6(mine.term),
    daily_cap_usd: caps.daily, term_cap_usd: caps.term,
    remaining_term_usd: round6(Math.max(0, caps.term - mine.term)),
    own_key_spent_term_usd: round6(mine.own_term),
    paused: s.kill_switch === "1"
  });
}

function round6(x) { return Math.round(Number(x || 0) * 1e6) / 1e6; }

// ---------- chat proxy ----------

async function chat(request, env, ctx, cors) {
  const s = await getSettings(env);
  const raw = await request.text();
  if (raw.length > Number(s.max_body_bytes)) return denied("too_large", 413);

  const a = await authStudent(request, env);
  if (a.error) return denied(a.error, 401);
  const st = a.student;

  let body;
  try { body = JSON.parse(raw); } catch (e) { return json({ error: "bad_json", message: "Request body is not valid JSON." }, 400); }

  const appId = String(request.headers.get("X-DMB-App") || body.app_id || "default").slice(0, 64);
  const assignmentId = String(request.headers.get("X-DMB-Assignment") || body.assignment_id || "").slice(0, 64);
  const appVersion = String(request.headers.get("X-DMB-Version") || "").slice(0, 32);
  const model = String(body.model || "");
  if (!appModels(appId).includes(model)) return denied("model_not_allowed", 400);
  if (!Array.isArray(body.messages) || body.messages.length === 0) {
    return json({ error: "bad_request", message: "messages must be a non empty array." }, 400);
  }

  const ownKey = String(request.headers.get("X-OpenRouter-Key") || "").trim();
  if (ownKey && !/^sk-or-[A-Za-z0-9_-]{10,}$/.test(ownKey)) {
    return json({ error: "bad_own_key", message: "That does not look like an OpenRouter key (it should start with sk-or-)." }, 400);
  }
  const keyMode = ownKey ? "own" : "class";
  const block = await checkAccess(env, st, s, !!ownKey);
  if (block) {
    const status = block === "rate_limit" ? 429 : 403;
    return denied(block, status);
  }

  // Only pass through allowlisted parameters.
  const maxTok = Math.min(Number(body.max_tokens || 1000), Number(s.max_tokens_cap));
  const temperature = body.temperature == null ? undefined : Math.max(0, Math.min(2, Number(body.temperature)));
  const messages = body.messages.map(m => ({ role: String(m.role), content: m.content }));
  const stream = body.stream === true;
  const upstreamBody = { model: model, messages: messages, max_tokens: maxTok, stream: stream, usage: { include: true } };
  if (temperature !== undefined) upstreamBody.temperature = temperature;

  const messagesJson = JSON.stringify(body.messages);
  const meta = {
    request_id: crypto.randomUUID(), started: Date.now(), student: st, app_id: appId,
    assignment_id: assignmentId, app_version: appVersion, model_requested: model,
    prompt_chars: messagesJson.length, prompt_sha256: await sha256Hex(messagesJson), streamed: stream,
    key_mode: keyMode
  };

  const base = env.OPENROUTER_BASE || "https://openrouter.ai/api/v1";
  const ac = new AbortController();
  let up;
  try {
    up = await fetch(base + "/chat/completions", {
      method: "POST",
      signal: ac.signal,
      headers: {
        "Authorization": "Bearer " + (ownKey || env.OPENROUTER_API_KEY),
        "Content-Type": "application/json",
        "HTTP-Referer": env.SITE_URL || "https://tedkwartler.com",
        "X-Title": "CSCI E-96 course apps"
      },
      body: JSON.stringify(upstreamBody)
    });
  } catch (e) {
    await logRow(env, meta, { status: "upstream_error" });
    return json({ error: "upstream_unreachable", message: "The model provider could not be reached. Try again." }, 502);
  }
  meta.ttfb = Date.now() - meta.started;

  if (!up.ok) {
    let detail = "";
    try {
      const j = await up.json();
      detail = errorDetail(j.error);
    } catch (e) { detail = ""; }
    await logRow(env, meta, { status: "upstream_error:" + up.status });
    // Pass a short provider message (no headers, no key) so students can act on it.
    if (ownKey && (up.status === 401 || up.status === 402)) {
      return json({ error: "own_key_rejected", status: up.status,
        message: up.status === 402 ? "Your OpenRouter account is out of credit. Add credit or switch back to the class code." :
          "OpenRouter rejected your key. Check it, or switch back to the class code." }, 502);
    }
    return json({ error: "upstream_error", status: up.status,
      message: ("This model's provider returned an error (" + up.status + "). " + detail + " Try again, or pick another model.").slice(0, 400) }, 502);
  }

  if (!stream) {
    const j = await up.json();
    const text = (j.choices && j.choices[0] && j.choices[0].message && j.choices[0].message.content) || "";
    const fin = (j.choices && j.choices[0] && j.choices[0].finish_reason) || null;
    const rec = await finalize(env, meta, { text: text, usage: j.usage, model_used: j.model, finish_reason: fin, status: "ok" });
    return json({ id: j.id, model: j.model, text: text, finish_reason: fin, usage: j.usage, dmb: rec });
  }

  // Streaming: forward SSE lines, hold back [DONE], append a signed dmb_usage event.
  const { readable, writable } = new TransformStream();
  const writer = writable.getWriter();
  const pump = async () => {
    const reader = up.body.getReader();
    const dec = new TextDecoder();
    let buf = "", text = "", usage = null, modelUsed = null, fin = null, aborted = false, streamError = "";
    const send = async (str) => {
      if (aborted) return;
      try { await writer.write(enc.encode(str)); } catch (e) { aborted = true; ac.abort(); }
    };
    try {
      while (true) {
        const { value, done } = await reader.read();
        if (done) break;
        buf += dec.decode(value, { stream: true });
        let idx;
        while ((idx = buf.indexOf("\n")) >= 0) {
          const line = buf.slice(0, idx).replace(/\r$/, "");
          buf = buf.slice(idx + 1);
          if (line.startsWith("data:")) {
            const data = line.slice(5).trim();
            if (data === "[DONE]") continue;
            try {
              const j = JSON.parse(data);
              const ch = j.choices && j.choices[0];
              if (ch && ch.delta && typeof ch.delta.content === "string") text += ch.delta.content;
              if (ch && ch.finish_reason) fin = ch.finish_reason;
              if (j.model) modelUsed = j.model;
              if (j.usage) usage = j.usage;
              if (j.error) streamError = errorDetail(j.error) || "The provider stopped with an error.";
            } catch (e) { /* pass partial or non JSON lines through untouched */ }
            await send(line + "\n\n");
          } else if (line.startsWith(":")) {
            await send(line + "\n\n"); // keep alive comments
          }
          if (aborted) break;
        }
        if (aborted) break;
      }
    } catch (e) {
      aborted = true;
    }
    const rec = await finalize(env, meta, {
      text: text, usage: usage, model_used: modelUsed, finish_reason: fin,
      status: aborted ? "client_abort" : (streamError ? "upstream_error:stream" : "ok")
    });
    await send("event: dmb_usage\ndata: " + JSON.stringify(rec) + "\n\n");
    await send("data: [DONE]\n\n");
    try { await writer.close(); } catch (e) { /* client gone */ }
  };
  ctx.waitUntil(pump());
  return new Response(readable, {
    status: 200,
    headers: { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store" }
  });
}

// Short, safe description of an OpenRouter error object (never includes keys).
function errorDetail(err) {
  if (!err) return "";
  const parts = [];
  if (err.metadata && err.metadata.provider_name) parts.push("Provider: " + err.metadata.provider_name + ".");
  let raw = err.metadata && err.metadata.raw;
  if (raw && typeof raw !== "string") { try { raw = JSON.stringify(raw); } catch (e) { raw = ""; } }
  const msg = raw || err.message || "";
  if (msg) parts.push(String(msg).replace(/\s+/g, " ").slice(0, 200));
  return parts.join(" ");
}

function estimateCost(model, inTok, outTok) {
  const m = MODELS[model];
  if (!m) return 0;
  return (inTok * m.in_per_m + outTok * m.out_per_m) / 1e6;
}

async function finalize(env, meta, r) {
  const u = r.usage || {};
  const inTok = Number(u.prompt_tokens || 0);
  const outTok = Number(u.completion_tokens || 0);
  let cost = Number(u.cost);
  let estimated = 0;
  if (!Number.isFinite(cost) || u.cost == null) {
    cost = estimateCost(meta.model_requested, inTok || Math.ceil(meta.prompt_chars / 4), outTok || Math.ceil(r.text.length / 4));
    estimated = 1;
  }
  const responseSha = await sha256Hex(r.text || "");
  const seqRow = await env.DB.prepare("UPDATE students SET seq = seq + 1, last_used_at = ? WHERE student_id = ? RETURNING seq")
    .bind(nowIso(), meta.student.student_id).first();
  const seq = seqRow ? seqRow.seq : null;
  const ts = nowIso();
  const record = {
    v: 1,
    kid: env.SIGNING_KID || "k1",
    request_id: meta.request_id,
    ts: ts,
    seq: seq,
    student_id: meta.student.student_id,
    app_id: meta.app_id,
    assignment_id: meta.assignment_id,
    model_requested: meta.model_requested,
    model_used: r.model_used || meta.model_requested,
    input_tokens: inTok,
    output_tokens: outTok,
    reasoning_tokens: Number((u.completion_tokens_details && u.completion_tokens_details.reasoning_tokens) || 0),
    cached_tokens: Number((u.prompt_tokens_details && u.prompt_tokens_details.cached_tokens) || 0),
    cost_usd: round6(cost),
    cost_estimated: estimated,
    finish_reason: r.finish_reason || null,
    status: r.status,
    key_mode: meta.key_mode,
    prompt_sha256: meta.prompt_sha256,
    response_sha256: responseSha
  };
  await logRow(env, meta, {
    ts: ts, status: r.status, model_used: record.model_used, input_tokens: inTok, output_tokens: outTok,
    cost_usd: cost, cost_estimated: estimated, finish_reason: record.finish_reason,
    response_chars: (r.text || "").length, response_sha256: responseSha, seq: seq
  });
  const payload = JSON.stringify(record);
  const sig = await sign(env, payload);
  return { payload: payload, sig: sig, kid: record.kid, record: record };
}

async function logRow(env, meta, f) {
  const ts = f.ts || nowIso();
  await env.DB.prepare(
    "INSERT INTO usage (request_id, ts, day, student_id, section, app_id, assignment_id, app_version, endpoint, model_requested, model_used, " +
    "input_tokens, output_tokens, total_tokens, cost_usd, cost_estimated, ttfb_ms, total_ms, streamed, status, finish_reason, " +
    "prompt_chars, response_chars, prompt_sha256, response_sha256, seq, key_mode) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)"
  ).bind(
    meta.request_id, ts, ts.slice(0, 10), meta.student.student_id, meta.student.section || null, meta.app_id, meta.assignment_id,
    meta.app_version, "chat", meta.model_requested, f.model_used || null,
    f.input_tokens || 0, f.output_tokens || 0, (f.input_tokens || 0) + (f.output_tokens || 0),
    Number(f.cost_usd || 0), f.cost_estimated || 0, meta.ttfb || null, Date.now() - meta.started, meta.streamed ? 1 : 0,
    f.status, f.finish_reason || null, meta.prompt_chars, f.response_chars || 0, meta.prompt_sha256, f.response_sha256 || null,
    f.seq || null, meta.key_mode || "class"
  ).run();
}

let signingKey = null;
async function sign(env, payload) {
  if (!env.SIGNING_PRIVATE_KEY) return null;
  if (!signingKey) {
    const jwk = JSON.parse(env.SIGNING_PRIVATE_KEY);
    signingKey = await crypto.subtle.importKey("jwk", jwk, { name: "Ed25519" }, false, ["sign"]);
  }
  const sig = await crypto.subtle.sign({ name: "Ed25519" }, signingKey, enc.encode(payload));
  return b64(sig);
}

// ---------- admin ----------

async function admin(request, env, url) {
  if (!env.ADMIN_TOKEN || !safeEqual(bearer(request), env.ADMIN_TOKEN)) {
    return json({ error: "unauthorized" }, 401);
  }
  const p = url.pathname.replace("/api/admin/", "");
  const m = request.method;

  if (p === "roster" && m === "POST") {
    // Body: { students: [{student_id, name, email, section, role}], reissue: false }
    const body = await request.json();
    const out = [];
    for (const r of body.students || []) {
      const id = String(r.student_id || "").trim();
      if (!id) continue;
      const existing = await env.DB.prepare("SELECT student_id FROM students WHERE student_id = ?").bind(id).first();
      if (existing && !body.reissue) {
        await env.DB.prepare("UPDATE students SET name = ?, email = ?, section = ?, role = ? WHERE student_id = ?")
          .bind(r.name || null, r.email || null, r.section || null, r.role || "student", id).run();
        out.push({ student_id: id, name: r.name || "", email: r.email || "", code: "(unchanged)" });
        continue;
      }
      const code = newCode();
      const h = await hashCode(env, code);
      if (existing) {
        await env.DB.prepare("UPDATE students SET code_hash = ?, status = 'active', name = ?, email = ?, section = ?, role = ? WHERE student_id = ?")
          .bind(h, r.name || null, r.email || null, r.section || null, r.role || "student", id).run();
      } else {
        await env.DB.prepare("INSERT INTO students (student_id, name, email, section, role, code_hash, created_at) VALUES (?,?,?,?,?,?,?)")
          .bind(id, r.name || null, r.email || null, r.section || null, r.role || "student", h, nowIso()).run();
      }
      out.push({ student_id: id, name: r.name || "", email: r.email || "", code: code });
    }
    return json({ issued: out, note: "Codes are shown once. Save this file privately." });
  }

  if (p === "code/status" && m === "POST") {
    const b = await request.json();
    if (!["active", "suspended", "revoked"].includes(b.status)) return json({ error: "bad_status" }, 400);
    await env.DB.prepare("UPDATE students SET status = ? WHERE student_id = ?").bind(b.status, String(b.student_id)).run();
    return json({ ok: true });
  }

  if (p === "caps" && m === "POST") {
    // Per student overrides. null clears the override.
    const b = await request.json();
    await env.DB.prepare("UPDATE students SET daily_cap_usd = ?, term_cap_usd = ? WHERE student_id = ?")
      .bind(b.daily_cap_usd ?? null, b.term_cap_usd ?? null, String(b.student_id)).run();
    return json({ ok: true });
  }

  if (p === "settings" && m === "GET") return json(await getSettings(env));
  if (p === "settings" && m === "POST") {
    const b = await request.json();
    for (const [k, v] of Object.entries(b)) {
      if (!(k in DEFAULT_SETTINGS)) return json({ error: "unknown_setting", key: k }, 400);
      await env.DB.prepare("INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
        .bind(k, String(v)).run();
    }
    return json(await getSettings(env));
  }

  if (p === "summary" && m === "GET") {
    const rows = await env.DB.prepare(
      "SELECT s.student_id, s.name, s.section, s.role, s.status, s.last_used_at, COUNT(u.id) AS calls, " +
      "COALESCE(SUM(CASE WHEN u.key_mode = 'class' THEN u.cost_usd END),0) AS cost_usd, " +
      "COALESCE(SUM(CASE WHEN u.key_mode = 'own' THEN u.cost_usd END),0) AS own_key_cost_usd, COALESCE(SUM(u.total_tokens),0) AS tokens, " +
      "COUNT(DISTINCT u.app_id) AS apps_used FROM students s LEFT JOIN usage u ON u.student_id = s.student_id " +
      "GROUP BY s.student_id ORDER BY cost_usd DESC"
    ).all();
    const cls = await classSpend(env);
    return json({ class_today_usd: round6(cls.today), class_term_usd: round6(cls.term), students: rows.results });
  }

  if (p === "usage.csv" && m === "GET") {
    const from = url.searchParams.get("from") || "0000";
    const to = url.searchParams.get("to") || "9999";
    const rows = await env.DB.prepare("SELECT * FROM usage WHERE day >= ? AND day <= ? ORDER BY id").bind(from, to).all();
    const r = rows.results || [];
    const cols = r.length ? Object.keys(r[0]) : ["id"];
    const esc = (v) => v == null ? "" : /[",\n]/.test(String(v)) ? '"' + String(v).replace(/"/g, '""') + '"' : String(v);
    const csv = [cols.join(",")].concat(r.map(row => cols.map(c => esc(row[c])).join(","))).join("\n");
    return new Response(csv, { headers: { "content-type": "text/csv; charset=utf-8", "cache-control": "no-store" } });
  }

  if (p === "check-models" && m === "GET") {
    const base = env.OPENROUTER_BASE || "https://openrouter.ai/api/v1";
    const r = await fetch(base + "/models");
    const j = await r.json();
    const live = {};
    for (const x of j.data || []) live[x.id] = x.pricing || {};
    const report = Object.keys(MODELS).map(id => ({
      id: id,
      available: id in live,
      live_in_per_m: live[id] ? Number(live[id].prompt) * 1e6 : null,
      live_out_per_m: live[id] ? Number(live[id].completion) * 1e6 : null,
      config_in_per_m: MODELS[id].in_per_m,
      config_out_per_m: MODELS[id].out_per_m
    }));
    return json({ models: report });
  }

  return json({ error: "not_found" }, 404);
}
