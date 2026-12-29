// AI assisted with Claude
// Refreshes data/openrouter_models.csv from OpenRouter's public model catalog
// and checks the Worker allowlist (worker/src/config.js) against it.
// Writes model_report.md and exits with code 0. The GitHub Action opens an
// issue when the report says the allowlist needs attention.
//
// Run locally: node tools/refresh_models.mjs
import { writeFileSync, mkdirSync } from "node:fs";
import { MODELS } from "../worker/src/config.js";

const PROVIDERS = /^(google|openai|anthropic|deepseek|meta-llama|mistralai|qwen|x-ai)\//;
const EXCLUDE = /:free|preview|audio|image/;
const PRICE_CHANGE = 0.2; // flag allowlist prices that moved more than 20 percent

const res = await fetch(process.env.OPENROUTER_MODELS_URL || "https://openrouter.ai/api/v1/models");
if (!res.ok) throw new Error("OpenRouter catalog returned " + res.status);
const data = (await res.json()).data || [];

const rows = data
  .filter(m => PROVIDERS.test(m.id) && !EXCLUDE.test(m.id))
  .map(m => ({
    id: m.id,
    name: m.name,
    in_per_m: Math.round(Number(m.pricing?.prompt || 0) * 1e6 * 1e6) / 1e6,
    out_per_m: Math.round(Number(m.pricing?.completion || 0) * 1e6 * 1e6) / 1e6,
    context_length: m.context_length ?? "",
    created: m.created ? new Date(m.created * 1000).toISOString().slice(0, 10) : ""
  }))
  .sort((a, b) => a.in_per_m - b.in_per_m || a.id.localeCompare(b.id));

const esc = v => /[",\n]/.test(String(v)) ? '"' + String(v).replace(/"/g, '""') + '"' : String(v);
const cols = ["id", "name", "in_per_m", "out_per_m", "context_length", "created"];
const csv = [cols.join(",")].concat(rows.map(r => cols.map(c => esc(r[c])).join(","))).join("\n") + "\n";
mkdirSync("data", { recursive: true });
writeFileSync("data/openrouter_models.csv", csv);

// Compare the allowlist with the live catalog.
const live = Object.fromEntries(data.map(m => [m.id, m]));
const missing = [];
const moved = [];
for (const [id, cfg] of Object.entries(MODELS)) {
  const m = live[id];
  if (!m) { missing.push(id); continue; }
  const inP = Number(m.pricing?.prompt || 0) * 1e6;
  const outP = Number(m.pricing?.completion || 0) * 1e6;
  const rel = (a, b) => (b === 0 ? (a === 0 ? 0 : 1) : Math.abs(a - b) / b);
  if (rel(inP, cfg.in_per_m) > PRICE_CHANGE || rel(outP, cfg.out_per_m) > PRICE_CHANGE) {
    moved.push(`${id}: config $${cfg.in_per_m} / $${cfg.out_per_m}, live $${inP.toFixed(3)} / $${outP.toFixed(3)} per M`);
  }
}

// Newest models from the tracked labs in the last 45 days, for ideas.
const cutoff = Date.now() / 1000 - 45 * 86400;
const recent = data
  .filter(m => PROVIDERS.test(m.id) && !EXCLUDE.test(m.id) && !/:batch|:tee/.test(m.id) && (m.created || 0) > cutoff)
  .sort((a, b) => (b.created || 0) - (a.created || 0))
  .slice(0, 15)
  .map(m => `${m.id} ($${(Number(m.pricing?.prompt || 0) * 1e6).toFixed(3)} / $${(Number(m.pricing?.completion || 0) * 1e6).toFixed(3)} per M)`);

const needsAttention = missing.length > 0 || moved.length > 0;
const today = new Date().toISOString().slice(0, 10);
let md = `# OpenRouter model check, ${today}\n\n${rows.length} models from tracked labs written to data/openrouter_models.csv.\n\n`;
md += `## Allowlist models no longer on OpenRouter\n${missing.length ? missing.map(x => "- " + x).join("\n") : "None."}\n\n`;
md += `## Allowlist prices that changed more than ${PRICE_CHANGE * 100}%\n${moved.length ? moved.map(x => "- " + x).join("\n") : "None."}\n\n`;
md += `## New models from tracked labs (last 45 days)\n${recent.length ? recent.map(x => "- " + x).join("\n") : "None."}\n\n`;
md += needsAttention
  ? "Action: edit worker/src/config.js, then run `npx wrangler deploy` in worker/ and `checkModels()` in R.\n"
  : "No action needed.\n";
writeFileSync("model_report.md", md);
writeFileSync("model_report_status.txt", needsAttention ? "attention" : "ok");
console.log(md);
