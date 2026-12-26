// FRAME account deletion, for email accounts. FRAME 1.0 keeps profiles on the device, so it doesn't
// call this. Deploy it when you turn on email sign-in.
//
// A signed-in viewer calls POST /functions/v1/delete-account with their session token. The
// function confirms who they are from that token, removes their profile pictures, then deletes
// their auth user; every table row that belongs to them is removed by the existing
// `on delete cascade` foreign keys. A viewer can only ever delete their own account.
//
// Uses the project's service role key, which Supabase provides to Edge Functions as the
// SUPABASE_SERVICE_ROLE_KEY environment variable. It never leaves the server.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return json(503, { error: "not_configured" });

  const token = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "").trim();
  if (!token) return json(401, { error: "not_signed_in" });

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  // Who is asking, from their own session token (never from the request body).
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  const user = userData?.user;
  if (userError || !user) return json(401, { error: "not_signed_in" });

  // Their profile pictures live in avatars/<user id>/.
  const { data: files } = await admin.storage.from("avatars").list(user.id, { limit: 100 });
  if (files && files.length > 0) {
    await admin.storage.from("avatars").remove(files.map((file) => `${user.id}/${file.name}`));
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
  if (deleteError) {
    console.error("delete-account failed", deleteError.status ?? "");
    return json(500, { error: "delete_failed" });
  }
  return json(200, { deleted: true });
});
