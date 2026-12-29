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
  max_tokens_cap: "16000",   // room for thinking (reasoning) tokens plus the answer
  max_body_bytes: "200000"
};

// Model allowlist, chosen Dec 29, 2026 from OpenRouter's live catalog
// (data/openrouter_models.csv, refreshed monthly by a GitHub Action).
// Prices (USD per million tokens) are used for the scale estimate in the apps
// and as a fallback; the Worker prefers the cost OpenRouter returns per call.
// context = context window in tokens. Check after edits: checkModels() in R.
export const MODELS = {
  "google/gemini-3.5-flash-lite":  { label: "Gemini 3.5 Flash Lite", in_per_m: 0.30,  out_per_m: 2.50,  context: 1048576 },
  "openai/gpt-6-luna":             { label: "GPT-6 Luna",            in_per_m: 0.10,  out_per_m: 0.50,  context: 1050000 },
  "anthropic/claude-haiku-5.5":    { label: "Claude Haiku 5.5",      in_per_m: 0.10,  out_per_m: 0.50,  context: 1000000 },
  "deepseek/deepseek-v4.1-flash":  { label: "DeepSeek V4.1 Flash",   in_per_m: 0.05,  out_per_m: 0.24,  context: 1048576 },
  "qwen/qwen3.8-flash":            { label: "Qwen3.8 Flash",         in_per_m: 0.15,  out_per_m: 0.47,  context: 1000000 },
  "mistralai/mistral-5-flash":     { label: "Mistral 5 Flash",       in_per_m: 0.084, out_per_m: 0.24,  context: 1048576 },
  "meta-llama/llama-4-maverick":   { label: "Llama 4 Maverick",      in_per_m: 0.35,  out_per_m: 1.00,  context: 524288 },
  "google/gemini-4-hydrogen":      { label: "Gemini 4 Hydrogen",     in_per_m: 1.50,  out_per_m: 7.50,  context: 1048576 },
  "openai/gpt-6.2-sol":            { label: "GPT-6.2 Sol",           in_per_m: 2.00,  out_per_m: 10.00, context: 1050000 },
  "anthropic/claude-sonnet-5.6":   { label: "Claude Sonnet 5.6",     in_per_m: 2.00,  out_per_m: 10.00, context: 1000000 }
};

// Which models each app may use. "default" applies to any app not listed.
export const APPS = {
  "default": { models: Object.keys(MODELS) }
};
