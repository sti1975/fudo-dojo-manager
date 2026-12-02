// Supabase Edge Function: invite-club-account
// Deploy with SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY set as function secrets.
// Manager-only endpoint. Never expose the service-role key to the browser.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const authHeader = req.headers.get("Authorization");
  if (!url || !serviceKey || !authHeader) return json({ error: "Missing server configuration or authorization" }, 401);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const callerClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY") ?? "", {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: callerData, error: callerError } = await callerClient.auth.getUser();
  if (callerError || !callerData.user) return json({ error: "Unauthorized" }, 401);

  const { data: membership, error: membershipError } = await admin
    .from("club_members").select("role,active").eq("user_id", callerData.user.id).maybeSingle();
  if (membershipError || !membership || membership.role !== "manager" || !membership.active)
    return json({ error: "Only the club manager can invite accounts" }, 403);

  let body: { email?: string; role?: string; athleteIds?: string[]; athleteLinks?: { athleteId?: string; relationship?: string }[]; firstName?: string; lastName?: string; displayName?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }
  const email = String(body.email ?? "").trim().toLowerCase();
  const role = String(body.role ?? "");
  const allowed = ["vice_president", "parent", "athlete"];
  const firstName = String(body.firstName ?? "").trim();
  const lastName = String(body.lastName ?? "").trim();
  const displayName = String(body.displayName ?? "").trim() || [firstName, lastName].filter(Boolean).join(" ");
  if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !allowed.includes(role) || !firstName || !lastName)
    return json({ error: "Valid email, supported role, first name and last name are required" }, 400);
  const rawLinks = Array.isArray(body.athleteLinks) ? body.athleteLinks : [];
  const normalizedLinks = rawLinks.map(link => ({
    athlete_id: String(link.athleteId ?? "").trim(),
    relationship: String(link.relationship ?? "parent"),
  })).filter(link => link.athlete_id);
  const legacyIds = Array.isArray(body.athleteIds) ? body.athleteIds.map(x => String(x).trim()).filter(Boolean) : [];
  const athleteLinks: { athlete_id: string; relationship: string }[] = [];
  const seenAthleteIds = new Set<string>();
  for (const link of normalizedLinks) {
    if (!seenAthleteIds.has(link.athlete_id)) {
      athleteLinks.push(link);
      seenAthleteIds.add(link.athlete_id);
    }
  }
  for (const id of legacyIds) {
    if (!seenAthleteIds.has(id)) {
      athleteLinks.push({ athlete_id: id, relationship: role === "athlete" ? "self" : "parent" });
      seenAthleteIds.add(id);
    }
  }
  const athleteIds = athleteLinks.map(link => link.athlete_id);
  if (athleteLinks.some(link => !["self", "parent", "guardian"].includes(link.relationship)))
    return json({ error: "Invalid athlete relationship" }, 400);
  if (role === "parent" && athleteIds.length === 0)
    return json({ error: "A parent account must be linked to at least one athlete" }, 400);
  if (role === "athlete" && (athleteIds.length !== 1 || athleteLinks[0]?.relationship !== "self"))
    return json({ error: "An athlete account must be linked to exactly one self profile" }, 400);

  if (athleteIds.length) {
    const { data: managerData, error: managerDataError } = await admin
      .from("dojo_data").select("payload").eq("user_id", callerData.user.id).maybeSingle();
    if (managerDataError) return json({ error: "Could not verify athlete records" }, 500);
    const athleteRows = Array.isArray(managerData?.payload?.athletes) ? managerData.payload.athletes : [];
    const knownAthleteIds = new Set(athleteRows.map((a: { id?: unknown }) => String(a.id ?? "")));
    if (athleteIds.some(id => !knownAthleteIds.has(id)))
      return json({ error: "One or more selected athlete profiles do not exist" }, 400);
  }

  const { data: invite, error: inviteError } = await admin.auth.admin.inviteUserByEmail(email, {
    data: { first_name: firstName, last_name: lastName, display_name: displayName },
  });
  if (inviteError || !invite.user) return json({ error: inviteError?.message ?? "Invite failed" }, 400);

  const userId = invite.user.id;
  const { error: memberInsertError } = await admin.from("club_members").insert({
    user_id: userId, role, active: true,
  });
  if (memberInsertError) return json({ error: "User invited but role assignment failed; manager must resolve the invitation" }, 500);

  const { error: profileError } = await admin.from("user_profiles").upsert({
    user_id: userId, first_name: firstName, last_name: lastName, display_name: displayName, email, updated_at: new Date().toISOString(),
  });
  if (profileError) return json({ error: "User invited but profile setup failed; manager must resolve the invitation" }, 500);

  if (athleteIds.length) {
    const links = athleteLinks.map(link => ({
      user_id: userId, athlete_id: link.athlete_id, relationship: role === "athlete" ? "self" : link.relationship,
      created_by: callerData.user.id,
    }));
    const { error: linkError } = await admin.from("athlete_account_links").insert(links);
    if (linkError) return json({ error: "User invited but athlete linking failed; manager must resolve the invitation" }, 500);
  }
  return json({ userId, email, role, linkedAthleteCount: athleteIds.length, invited: true }, 201);
});
