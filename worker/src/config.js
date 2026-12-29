// AI assisted with Claude
// Course configuration. Edit, then redeploy (npx wrangler deploy).
// Limits that change during the term (caps, kill switch) live in the D1
// settings table instead, so they can change without a redeploy.

// Default values for the settings table. Any key set in D1 overrides these.
export const DEFAULT_SETTINGS = {
  kill_switch: "0",             // "1" pauses all student traffic
  term_end: "2027-05-16",       // codes stop working on this date (UTC)
  student_daily_cap_usd: "1.00",
  student_term_cap_usd: "5.00",
  class_daily_cap_usd: "25.00",
  class_term_cap_usd: "250.00",
  requests_per_minute: "20",
  max_tokens_cap: "4000",
  max_body_bytes: "200000"
};

// Model allowlist. Prices are fallbacks only (USD per million tokens);
// the Worker prefers the cost OpenRouter returns with each response.
// CHECK THESE IDS AT THE START OF TERM: GET /api/admin/check-models
export const MODELS = {
  "google/gemini-2.5-flash":               { label: "Gemini 2.5 Flash",   tier: "class",   in_per_m: 0.30, out_per_m: 2.50 },
  "google/gemini-2.5-flash-lite":          { label: "Gemini 2.5 Flash Lite", tier: "class", in_per_m: 0.10, out_per_m: 0.40 },
  "openai/gpt-4o-mini":                    { label: "GPT-4o mini",        tier: "class",   in_per_m: 0.15, out_per_m: 0.60 },
  "anthropic/claude-haiku-4.5":            { label: "Claude Haiku 4.5",   tier: "class",   in_per_m: 1.00, out_per_m: 5.00 },
  "meta-llama/llama-3.3-70b-instruct":     { label: "Llama 3.3 70B",      tier: "class",   in_per_m: 0.13, out_per_m: 0.40 },
  "deepseek/deepseek-chat":                { label: "DeepSeek V3",        tier: "class",   in_per_m: 0.30, out_per_m: 0.85 },
  "google/gemini-2.5-pro":                 { label: "Gemini 2.5 Pro",     tier: "premium", in_per_m: 1.25, out_per_m: 10.00 },
  "openai/gpt-5":                          { label: "GPT-5",              tier: "premium", in_per_m: 1.25, out_per_m: 10.00 },
  "anthropic/claude-sonnet-4.5":           { label: "Claude Sonnet 4.5",  tier: "premium", in_per_m: 3.00, out_per_m: 15.00 }
};

// Which models each app may use. "default" applies to any app not listed.
// Premium models are only open to apps that list them.
export const APPS = {
  "default": { models: ["google/gemini-2.5-flash", "google/gemini-2.5-flash-lite", "openai/gpt-4o-mini",
                        "anthropic/claude-haiku-4.5", "meta-llama/llama-3.3-70b-instruct", "deepseek/deepseek-chat"] },
  "model-comparison": { models: ["google/gemini-2.5-flash", "google/gemini-2.5-flash-lite", "openai/gpt-4o-mini",
                                 "anthropic/claude-haiku-4.5", "meta-llama/llama-3.3-70b-instruct", "deepseek/deepseek-chat",
                                 "google/gemini-2.5-pro", "openai/gpt-5", "anthropic/claude-sonnet-4.5"] }
};
