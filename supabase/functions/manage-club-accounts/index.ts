import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "28d1d3d3-e949-47e1-a4a5-a084450f1cf4";
const APP_URL = Deno.env.get("APP_URL") ?? "https://sti1975.github.io/fudo-dojo-manager/";

Deno.serve(async (req: Request) => {
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const authHeader = req.headers.get("Authorization");
  if (!url || !serviceKey || !anonKey || !authHeader) return json({ error: "Missing server configuration or authorization" }, 401);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: callerData, error: callerError } = await caller.auth.getUser();
  if (callerError || !callerData.user || callerData.user.id !== OWNER_USER_ID) return json({ error: "Brak uprawnień administratora aplikacji." }, 403);

  const { data: ownerMember, error: ownerError } = await admin.from("club_members")
    .select("role,active").eq("user_id", OWNER_USER_ID).maybeSingle();
  if (ownerError || !ownerMember || ownerMember.role !== "manager" || !ownerMember.active) {
    return json({ error: "Konto właściciela nie ma aktywnych uprawnień kierownika." }, 403);
  }

  let body: { action?: string; userId?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }
  const action = String(body.action ?? "");

  const { data: members, error: memberError } = await admin.from("club_members")
    .select("user_id,role,active,created_at").order("created_at", { ascending: true });
  if (memberError) return json({ error: "Nie udało się pobrać kont ośrodka." }, 500);

  const memberById = new Map((members ?? []).map((m) => [m.user_id, m]));
  const listUsers = async () => {
    const all: any[] = [];
    for (let page = 1; page <= 20; page++) {
      const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 100 });
      if (error) throw error;
      const batch = data.users ?? [];
      all.push(...batch);
      if (batch.length < 100) break;
    }
    const ids = [...memberById.keys()];
    const { data: profiles, error: profileError } = ids.length
      ? await admin.from("user_profiles").select("user_id,first_name,last_name,display_name,email,title").in("user_id", ids)
      : { data: [], error: null };
    if (profileError) throw profileError;
    const profileById = new Map((profiles ?? []).map((p) => [p.user_id, p]));
    return (members ?? []).map((m) => {
      const u = all.find((x) => x.id === m.user_id);
      const p = profileById.get(m.user_id);
      const emailConfirmed = Boolean(u?.email_confirmed_at);
      const passwordMarker = u?.user_metadata?.fudo_must_set_password;
      const mustSetPassword = passwordMarker === true;
      // Supabase Admin listUsers does not expose encrypted_password. The app's
      // invite flow sets this marker to true until the user chooses a password;
      // legacy accounts with no marker predate that flow and remain usable.
      const status = !u ? "unknown" : !emailConfirmed ? "email_pending" : mustSetPassword ? "password_required" : m.user_id === OWNER_USER_ID ? "owner" : "ready";
      return {
        userId: m.user_id,
        email: u?.email ?? p?.email ?? "",
        firstName: p?.first_name ?? u?.user_metadata?.first_name ?? "",
        lastName: p?.last_name ?? u?.user_metadata?.last_name ?? "",
        displayName: p?.display_name ?? u?.user_metadata?.display_name ?? "",
        role: m.role,
        active: m.active,
        emailConfirmed,
        mustSetPassword,
        status,
        createdAt: m.created_at,
      };
    });
  };

  if (action === "list") {
    try { return json({ accounts: await listUsers() }); }
    catch (e) { console.error("account list failed", e?.message); return json({ error: "Nie udało się pobrać statusów kont." }, 500); }
  }

  const userId = String(body.userId ?? "");
  if (!userId || userId === OWNER_USER_ID || !memberById.has(userId)) return json({ error: "Nieprawidłowe konto docelowe." }, 400);
  const targetMember = memberById.get(userId);
  if (!targetMember?.active) return json({ error: "Konto docelowe jest nieaktywne." }, 400);

  const { data: targetData, error: targetError } = await admin.auth.admin.getUserById(userId);
  if (targetError || !targetData.user) return json({ error: "Nie znaleziono konta użytkownika." }, 404);
  const target = targetData.user;
  const email = target.email ?? "";
  if (!email) return json({ error: "Konto nie ma adresu e-mail." }, 400);

  if (action === "resend_confirmation") {
    if (target.email_confirmed_at) return json({ error: "Ten adres e-mail jest już potwierdzony." }, 400);
    console.info("owner account action", { action, actor: callerData.user.id, target: userId });
    const { error } = await caller.auth.resend({ type: "signup", email, options: { emailRedirectTo: APP_URL } });
    if (error) { console.error("resend confirmation failed", error.message); return json({ error: "Nie udało się ponownie wysłać potwierdzenia. " + error.message }, 400); }
    return json({ ok: true, message: "Wysłano ponownie wiadomość potwierdzającą adres e-mail." });
  }

  if (action === "send_reset") {
    if (!target.email_confirmed_at) return json({ error: "Najpierw trzeba potwierdzić adres e-mail." }, 400);
    console.info("owner account action", { action, actor: callerData.user.id, target: userId });
    const { error } = await caller.auth.resetPasswordForEmail(email, { redirectTo: APP_URL });
    if (error) { console.error("reset email failed", error.message); return json({ error: "Nie udało się wysłać linku zmiany hasła. " + error.message }, 400); }
    return json({ ok: true, message: "Wysłano link do ustawienia nowego hasła." });
  }

  if (action === "set_temporary_password") {
    if (!target.email_confirmed_at) return json({ error: "Nie ustawiam hasła przed potwierdzeniem adresu e-mail." }, 400);
    const bytes = new Uint8Array(18);
    crypto.getRandomValues(bytes);
    const temporaryPassword = "Fudo-" + Array.from(bytes, (b) => b.toString(36).padStart(2, "0")).join("") + "!";
    console.info("owner account action", { action, actor: callerData.user.id, target: userId });
    const nextMetadata = { ...(target.user_metadata ?? {}), fudo_must_set_password: true };
    const { error } = await admin.auth.admin.updateUserById(userId, {
      password: temporaryPassword,
      user_metadata: nextMetadata,
    });
    if (error) { console.error("temporary password update failed", error.message); return json({ error: "Nie udało się ustawić hasła tymczasowego." }, 500); }
    return json({
      ok: true,
      temporaryPassword,
      message: "Hasło tymczasowe ustawiono. Po zalogowaniu użytkownik będzie musiał utworzyć własne hasło.",
    });
  }

  return json({ error: "Nieobsługiwana operacja." }, 400);
});
