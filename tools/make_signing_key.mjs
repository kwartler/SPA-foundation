// AI assisted with Claude
// Generates an Ed25519 key pair for signing usage records.
// Run:  node tools/make_signing_key.mjs
// Paste the PRIVATE JWK into:  npx wrangler secret put SIGNING_PRIVATE_KEY
// Keep the public key (x) in tools/public_keys.json so old exports still verify.
import { generateKeyPairSync } from "node:crypto";

const { privateKey, publicKey } = generateKeyPairSync("ed25519");
const priv = privateKey.export({ format: "jwk" });
const pub = publicKey.export({ format: "jwk" });

console.log("PRIVATE JWK (secret, paste into wrangler, never commit):");
console.log(JSON.stringify(priv));
console.log("");
console.log("PUBLIC key x (safe to commit in tools/public_keys.json):");
console.log(pub.x);
