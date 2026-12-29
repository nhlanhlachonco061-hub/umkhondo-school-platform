// Sets a new password for someone who has a reset code from their school.
// There is no login at this point: the one-time code is the proof. It is checked by the database.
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
  const code = typeof b?.code === "string" ? b.code.slice(0, 40) : "", password = typeof b?.password === "string" ? b.password : "";
  if (!code) return say(400, { error: "code" });
  if (password.length < 10 || password.length > 72) return say(400, { error: "password" });

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  const who = await db.rpc("claim_reset", { p_code: code });
  if (who.error) { console.error("claim", who.error.code); return say(500, { error: "server" }); }
  if (!who.data) return say(400, { error: "code" });

  const { error } = await db.auth.admin.updateUserById(who.data, { password });
  if (error) {
    await db.rpc("release_reset", { p_code: code });
    if (error.code === "weak_password") return say(400, { error: "password" });
    console.error("update", error.code);
    return say(500, { error: "server" });
  }
  return say(200, { ok: true });
});
