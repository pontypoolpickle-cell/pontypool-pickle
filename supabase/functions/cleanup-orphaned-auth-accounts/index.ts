// One-off cleanup tool for Supabase Auth accounts left behind by the old
// "Delete Account" admin action.
//
// Before this fix (see the "deleteAccount" action in supabase/functions/
// admin-actions/index.ts), removing a player from the admin screen only
// deleted their `users` row - it never deleted the matching real Supabase
// Auth account (auth.users), because that requires the service_role key and
// the browser only ever had the anon key. Supabase Auth enforces unique
// emails independently of the `users` table, so anyone removed this way
// before the fix is still sitting in auth.users and can never re-register
// with the same email - Auth rejects it as "already registered" even
// though they're nowhere to be found in the Users table.
//
// This function finds exactly those orphans (an auth.users account with no
// `users` row pointing at it via auth_user_id) and deletes them, freeing up
// their email for a fresh sign-up. It's deliberately a one-off operational
// tool, not something the website calls - same reasoning (and the same
// shared-secret gating) as migrate-users-to-auth/index.ts.
//
// Usage:
//   curl -X POST 'https://<project-ref>.supabase.co/functions/v1/cleanup-orphaned-auth-accounts' \
//     -H 'Content-Type: application/json' \
//     -H 'x-migration-secret: <MIGRATION_ADMIN_SECRET>' \
//     -d '{"dryRun": true}'
//
// Run with `"dryRun": true` first to see exactly who would be deleted
// without changing anything. Pass `"emails": ["her@example.com"]` to only
// delete specific orphaned accounts (e.g. just the one person who's
// currently blocked) rather than every orphan found - recommended the first
// time this runs, since it's irreversible. Omit `emails` (or dryRun: false)
// to sweep every orphan at once.
//
// Required secrets (same as migrate-users-to-auth):
//   MIGRATION_ADMIN_SECRET     - a random string only you know
//   SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY - auto-injected by Supabase
//
// Deploy: `supabase functions deploy cleanup-orphaned-auth-accounts --no-verify-jwt`
// (--no-verify-jwt for the same reason as migrate-users-to-auth: this is
// invoked directly with the migration secret, not a logged-in browser
// session).

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const MIGRATION_ADMIN_SECRET = Deno.env.get("MIGRATION_ADMIN_SECRET");
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, x-migration-secret"
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS }
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { status: 200, headers: CORS_HEADERS });

  if (!MIGRATION_ADMIN_SECRET) {
    return jsonResponse({ error: "MIGRATION_ADMIN_SECRET is not configured on the server." }, 500);
  }
  if (req.headers.get("x-migration-secret") !== MIGRATION_ADMIN_SECRET) {
    return jsonResponse({ error: "Unauthorized." }, 401);
  }

  let payload: { dryRun?: boolean; emails?: string[] } = {};
  try {
    payload = await req.json();
  } catch {
    // No body / not JSON - treat as defaults (dryRun: false, every orphan).
  }
  const dryRun = !!payload.dryRun;
  const targetEmails = (payload.emails || []).map((e) => e.toLowerCase().trim()).filter(Boolean);

  const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  const { data: linkedRows, error: linkedErr } = await admin.from("users").select("auth_user_id").not("auth_user_id", "is", null);
  if (linkedErr) return jsonResponse({ error: linkedErr.message }, 500);
  const linkedAuthIds = new Set((linkedRows || []).map((r) => r.auth_user_id));

  // listUsers() is paginated (1000 per page max) - walk every page so this
  // still finds every orphan on a club with a large membership history.
  const allAuthUsers: { id: string; email?: string | null; created_at?: string }[] = [];
  let page = 1;
  while (true) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) return jsonResponse({ error: error.message }, 500);
    const users = data?.users || [];
    allAuthUsers.push(...users);
    if (users.length < 1000) break;
    page += 1;
  }

  const orphans = allAuthUsers.filter((u) => !linkedAuthIds.has(u.id));
  const candidates = targetEmails.length > 0
    ? orphans.filter((u) => targetEmails.includes((u.email || "").toLowerCase()))
    : orphans;

  const deleted: Record<string, unknown>[] = [];
  const errors: Record<string, unknown>[] = [];

  for (const user of candidates) {
    if (dryRun) {
      deleted.push({ id: user.id, email: user.email, createdAt: user.created_at, dryRun: true });
      continue;
    }
    const { error } = await admin.auth.admin.deleteUser(user.id);
    if (error) {
      errors.push({ id: user.id, email: user.email, error: error.message });
    } else {
      deleted.push({ id: user.id, email: user.email });
    }
  }

  return jsonResponse({
    dryRun,
    orphanCount: orphans.length,
    targetedEmails: targetEmails.length > 0 ? targetEmails : undefined,
    deletedCount: deleted.length,
    deleted,
    errorCount: errors.length,
    errors
  });
});
