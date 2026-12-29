// AI assisted with Claude
// Course configuration. Edit, then redeploy (npx wrangler deploy).
// Limits that change during the term (caps, kill switch) live in the D1
// settings table instead, so they can change without a redeploy.

// Default values for the settings table. Any key set in D1 overrides these.
export const DEFAULT_SETTINGS = {
  kill_switch: "0",             // "1" pauses all student traffic on the course key
  term_end: "2027-05-16",       // codes stop working on this date (UTC)
  student_daily_cap_usd: "1.00",
  student_term_cap_usd: "5.00",
  class_daily_cap_usd: "25.00",
  class_term_cap_usd: "250.00",
  requests_per_minute: "20",
  max_tokens_cap: "4000",
  max_body_bytes: "200000"
};

// Model allowlist, chosen Dec 29, 2026 from OpenRouter's live catalog
// (data/openrouter_models.csv, refreshed monthly by a GitHub Action).
// Prices are fallbacks only (USD per million tokens); the Worker prefers the
// cost OpenRouter returns with each response.
// Check at the start of term and after edits: checkModels() in R.
export const MODELS = {
  // Class tier: cheap, current, one per lab, mix of closed and open weight.
  "google/gemini-3.5-flash-lite":  { label: "Gemini 3.5 Flash Lite", tier: "class",   in_per_m: 0.30,  out_per_m: 2.50 },
  "openai/gpt-6-luna":             { label: "GPT-6 Luna",            tier: "class",   in_per_m: 0.10,  out_per_m: 0.50 },
  "anthropic/claude-haiku-5.5":    { label: "Claude Haiku 5.5",      tier: "class",   in_per_m: 0.10,  out_per_m: 0.50 },
  "deepseek/deepseek-v4.1-flash":  { label: "DeepSeek V4.1 Flash",   tier: "class",   in_per_m: 0.05,  out_per_m: 0.24 },
  "qwen/qwen3.8-flash":            { label: "Qwen3.8 Flash",         tier: "class",   in_per_m: 0.15,  out_per_m: 0.47 },
  "mistralai/mistral-5-flash":     { label: "Mistral 5 Flash",       tier: "class",   in_per_m: 0.084, out_per_m: 0.24 },
  "meta-llama/llama-4-maverick":   { label: "Llama 4 Maverick",      tier: "class",   in_per_m: 0.35,  out_per_m: 1.00 },
  // Premium tier: current mid flagship models, similar price band, comparison app only.
  "google/gemini-4-hydrogen":      { label: "Gemini 4 Hydrogen",     tier: "premium", in_per_m: 1.50,  out_per_m: 7.50 },
  "openai/gpt-6.2-sol":            { label: "GPT-6.2 Sol",           tier: "premium", in_per_m: 2.00,  out_per_m: 10.00 },
  "anthropic/claude-sonnet-5.6":   { label: "Claude Sonnet 5.6",     tier: "premium", in_per_m: 2.00,  out_per_m: 10.00 }
};

const CLASS_MODELS = Object.keys(MODELS).filter(id => MODELS[id].tier === "class");
const ALL_MODELS = Object.keys(MODELS);

// Which models each app may use. "default" applies to any app not listed.
// Premium models are only open to apps that list them.
export const APPS = {
  "default": { models: CLASS_MODELS },
  "model-comparison": { models: ALL_MODELS }
};
