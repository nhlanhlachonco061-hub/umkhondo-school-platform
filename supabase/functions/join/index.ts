// Creates an account for someone who has an invitation code from their school.
// There is no login yet at this point: the one-time code is the proof. It is checked by the database.
import { createClient } from "npm:@supabase/supabase-js@2.121.0";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Content-Type": "application/json",
};
const say = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (req.method !== "POST") return say(405, { error: "method" });
  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return say(400, { error: "input" }); }
  const text = (k: string, max: number) => typeof b?.[k] === "string" ? (b[k] as string).slice(0, max + 1) : "";
  const code = text("code", 40), email = text("email", 200).trim().toLowerCase(), password = text("password", 72), full_name = text("name", 100).trim();
  if (!code || !full_name || full_name.length > 100 || email.length > 200 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return say(400, { error: "input" });
  if (password.length < 10 || password.length > 72) return say(400, { error: "password" });

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  const good = await db.rpc("code_works", { p_code: code });
  if (good.error) { console.error("check", good.error.code); return say(500, { error: "server" }); }
  if (!good.data) return say(400, { error: "code" });

  const made = await db.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { full_name } });
  if (made.error) {
    const c = made.error.code;
    if (c === "email_exists" || c === "user_already_exists") return say(409, { error: "exists" });
    if (c === "weak_password") return say(400, { error: "password" });
    console.error("create", c); return say(500, { error: "server" });
  }
  // If the code was used by someone else in the meantime, the new account is taken away again.
  const used = await db.rpc("use_code_for", { p_code: code, p_user: made.data.user.id });
  if (used.error) {
    await db.auth.admin.deleteUser(made.data.user.id);
    return used.error.hint === "bad_code" ? say(400, { error: "code" }) : say(500, { error: "server" });
  }
  return say(200, { ok: true });
});
