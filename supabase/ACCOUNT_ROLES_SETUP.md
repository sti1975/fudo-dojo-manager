# Account roles and profile-photo review — setup notes

The account module includes manager account invitations, linked parent/athlete profiles, read-only vice-president access, limited profile editing, payment confirmation, and manual profile-photo approval. The existing manager-owned `dojo_data` row remains the source of truth; no existing data is copied or deleted.

## Important
- Apply the SQL files in the order below. Do not invite accounts until all SQL has been applied and the manager has been bootstrapped.
- The manager's Auth user UUID must be inserted into `club_members` with role `manager`. The app intentionally does not grant manager permissions to accounts without an explicit active role.
- `get_club_data_for_account()` reads the manager's existing `dojo_data` row through a security-definer RPC. Vice president receives a read-only full club snapshot; parent/athlete receives only linked athlete records and related attendance, points, events, competitions, and payments.
- Parents/athletes can update only date of birth, weight, phone, and email through `update_linked_athlete_profile()`. First name, last name, rank, groups, status, and club data remain manager-controlled.
- Vice president can confirm or reverse payment records only through `set_club_payment()`; this does not grant permission to update the full club JSON.
- Photos are stored in a private bucket. They remain pending until the manager approves them. The app displays approved photos through short-lived signed URLs. The manager should visually check that the photo shows the correct athlete's face.
- Do not expose `SUPABASE_SERVICE_ROLE_KEY` in `config.js`, GitHub Pages, or browser code.

## Apply in Supabase SQL Editor
1. `supabase/account_roles_and_photo_review.sql`
2. `supabase/account_role_guard.sql`
3. `supabase/account_data_access.sql`
4. `supabase/account_profile_updates.sql`
5. `supabase/account_payment_permissions.sql`

Then deploy `supabase/functions/invite-club-account/index.ts` as the `invite-club-account` Edge Function.

Set Edge Function secrets:
- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`

## Bootstrap the manager
In Supabase Authentication > Users, find the manager's verified Auth user UUID. Run the following, replacing the UUID:

```sql
insert into public.club_members(user_id, role, active)
values ('YOUR_AUTH_USER_UUID', 'manager', true)
on conflict (user_id) do update set role = 'manager', active = true;
```

Only after this step should the manager open the Konta tab and send invitations.

## Roles
- **Manager:** full app access, account invitations, profile/photo moderation, exports.
- **Vice president:** read-only access to athletes, points, reports, and exports; can confirm or reverse payment records only. Cannot edit attendance, points, or athlete records.
- **Parent:** can view linked athletes and their attendance/points; can edit only permitted profile fields and submit a photo for review. A parent account may link to several athletes and switch the active profile in the app.
- **Athlete:** can view their own profile, attendance, and points; can edit only permitted profile fields and submit a photo for review.

The manager remains responsible for creating athlete records and assigning links to parent/athlete accounts. This is a staged release: test with one parent and one vice-president account before inviting the full club.
