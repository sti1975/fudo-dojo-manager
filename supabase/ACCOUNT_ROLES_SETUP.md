# Account roles and profile-photo review — setup notes

This is an additive foundation for the upcoming account/permissions UI. It deliberately does not change or delete existing rows in `dojo_data`.

## Important before deployment
- Current app data is stored as one private `dojo_data` JSON row per authenticated user. Multi-user access to a shared club dataset requires a separate data-model migration and a server-enforced authorization layer; this SQL alone does not make the existing app multi-user.
- Do not give the vice-president or family accounts access to the existing `dojo_data` row. Keep the current row restricted to its owner until the shared-club migration is deployed.
- `club_members` grants roles. The manager's own user UUID must be inserted manually by the project owner after verifying the account.
- The invite Edge Function requires Supabase Edge Function secrets `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`. Never place the service-role key in `config.js`, GitHub Pages, or browser code.
- Photo bucket is private. Uploaded photos create a `pending` review row. The UI must only show an approved image after manager approval, using a short-lived signed URL.

## Apply
Run `supabase/account_roles_and_photo_review.sql` in Supabase SQL Editor. Then deploy `supabase/functions/invite-club-account/index.ts` as the `invite-club-account` Edge Function.

## Bootstrap the manager
After finding the manager's Auth user UUID in Supabase Authentication > Users, run (replace the UUID):
```sql
insert into public.club_members(user_id, role, active)
values ('YOUR_AUTH_USER_UUID', 'manager', true)
on conflict (user_id) do update set role = 'manager', active = true;
```

This migration creates role/link/photo-review tables and private storage policies. The front-end account management, role-specific panels, safe shared-data access, and photo moderation screens still need to be connected in a subsequent app-code change before inviting other users.
