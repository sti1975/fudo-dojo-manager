# Account roles and profile-photo review — setup notes

The account module includes manager account invitations, linked parent/athlete profiles, full vice-president editing, limited profile editing, payment confirmation, and manual profile-photo approval. The existing manager-owned `dojo_data` row remains the source of truth; no existing data is copied or deleted.

## Important
- Apply the SQL files in the order below. Do not invite accounts until all SQL has been applied and the manager has been bootstrapped.
- The manager's Auth user UUID must be inserted into `club_members` with role `manager`. The app intentionally does not grant manager permissions to accounts without an explicit active role.
- `get_club_data_for_account()` reads the manager's existing `dojo_data` row through a security-definer RPC. The vice president can edit the full club dataset through `save_club_data_for_account()` and receives realtime updates to the manager's shared row. Parent/athlete receives only linked athlete records and related attendance, points, events, competitions, and payments.
- Parents/athletes can update only date of birth, weight, phone, and email through `update_linked_athlete_profile()`. First name, last name, rank, groups, status, and club data remain manager-controlled.
- Vice president can edit athlete profiles, attendance, points, trainings, events, competitions, payments, and other shared club data. They cannot invite, deactivate, or change account roles. Shared writes are performed through the `save_club_data_for_account()` security-definer RPC, not direct browser writes to the manager's data row.
- Account profiles have separate `first_name` and `last_name` fields. The manager can correct names for existing accounts; every account holder can update their own name.
- The manager can link their own Auth account to their athlete card from the Data tab. `account_manager_athlete_link_permissions.sql` grants table privileges while RLS continues to allow link changes only for the manager; regular accounts cannot administer links.
- Account titles (`title`) can be assigned or changed only by the manager. The `get_club_account_badges()` RPC exposes only active account names and titles to signed-in club members; it does not expose email addresses or phone numbers. Titles appear in the dojo team directory and beside the signed-in account name.
- Photos are stored in a private bucket. They remain pending until the manager approves them. The app displays approved photos through short-lived signed URLs. The manager should visually check that the photo shows the correct athlete's face.
- Do not expose `SUPABASE_SERVICE_ROLE_KEY` in `config.js`, GitHub Pages, or browser code.

## Apply in Supabase SQL Editor
1. `supabase/account_roles_and_photo_review.sql`
2. `supabase/account_role_guard.sql`
3. `supabase/account_data_access.sql`
4. `supabase/account_profile_updates.sql`
5. `supabase/account_payment_permissions.sql`
6. `supabase/account_vp_edit_permissions.sql`
7. `supabase/account_titles.sql`
8. `supabase/account_manager_athlete_link_permissions.sql`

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
- **Vice president:** full editing of club data, including athlete profiles, attendance, points, training creation/editing, events, competitions, and payments. Cannot manage accounts or change roles.
- **Parent:** can view linked athletes and their attendance/points; can edit only permitted profile fields and submit a photo for review. A parent account may link to several athletes and switch the active profile in the app.
- **Athlete:** can view their own profile, attendance, and points; can edit only permitted profile fields and submit a photo for review.

The manager remains responsible for creating athlete records and assigning links to parent/athlete accounts. This is a staged release: test with one parent and one vice-president account before inviting the full club.
