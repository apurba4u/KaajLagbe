# KaajLagbe

KaajLagbe is a verified labour finding and booking marketplace built with Flutter and Supabase. Customers post jobs and book verified labours (Electricians, Plumbers, Cleaners, Painters, Gardeners, Carpenters, Moving Helpers). Labours create profiles, showcase skills, accept bookings, verify work on-site, and earn skill-specific scores and badges.

## Architecture & Technology Stack

- **Mobile Application**: Flutter (Android & iOS), Material 3 design system.
- **Admin Panel**: Flutter Web (unified in repository).
- **Design System**: Kinetic Trust (Stitch MCP design tokens: Plus Jakarta Sans, `#E83E4D` Coral Red, `#168653` Verified Forest Green, `#D97706` Amber Alert).
- **State Management**: Riverpod.
- **Backend & Database**: Supabase (Auth, PostgreSQL, Realtime, Storage, RLS).
- **Push Notifications**: Firebase Cloud Messaging (FCM).
- **Maps**: OpenStreetMap / flutter_map.

## Project Structure

```
lib/
├── core/
│   ├── config/       # Environment & client configurations
│   ├── theme/        # Kinetic Trust theme tokens (colors, typography, theme)
│   ├── network/      # API & Supabase clients
│   └── utils/        # Common formatters & business rule validators
└── features/         # Feature-first domain modules
    ├── auth/         # Phone OTP auth, role selection & profile setup
    ├── verification/ # NID identity verification
    ├── labour/       # Labour profiles, skills & badges
    ├── booking/      # Work-hour matching, bookings & QR check-in
    ├── chat/         # In-app real-time chat & scope agreement
    ├── payment/      # Secure Payment (Sandbox simulation)
    ├── review/       # Skill-specific voting & scoring
    ├── dispute/      # Complaints & evidence handling
    └── admin/        # Admin web portal
```

---

## System Architecture

```mermaid
flowchart LR
    Mobile["Flutter Mobile App (BN / EN)"] -->|"Supabase Auth + RPC + RLS"| Supa["Supabase (PostgreSQL + Auth + Storage + Realtime)"]
    Admin["Flutter Web Admin Portal (lib/admin_main.dart)"] -->|"Admin-only RPCs & RLS"| Supa
    Supa -->|"DB Webhook on notifications INSERT"| Edge["Edge Function: send-fcm-notification"]
    Edge -->|"Optional FCM HTTP v1"| FCM["Firebase Cloud Messaging"]
    FCM -.->|"Push (when FCM_ENABLED=true)"| Mobile
```

---

## Database Tables

| Table | Purpose |
| :--- | :--- |
| `users` | User profiles, `role` (`customer`/`labour`/`admin`), and `account_status` |
| `identity_verifications` | NID / Passport submissions and admin review status |
| `skills` | Master catalogue of marketplace skills |
| `labour_profiles` | Worker bio, service area, hourly rate, and working hours |
| `labour_skills` | Worker-claimed skills with server-calculated `score` and `badge_active` |
| `jobs` | Customer job postings |
| `chat_messages` | Job-linked real-time messages between customer and labour |
| `bookings` | Scheduled bookings with work-hour matching and status lifecycle |
| `booking_status_history` | Immutable audit trail of booking state transitions |
| `work_breaks` | Optional scheduled rest breaks on a booking |
| `booking_checkin_codes` | 6-digit OTP and QR payload for on-site verification |
| `work_sessions` | Verified on-site check-in/check-out records and attempt locks |
| `skill_votes` | Customer post-completion votes (`+1` / `-0.5`) per `(customer, labour, skill)` |
| `complaints` | Booking disputes filed by participants |
| `complaint_evidence` | Private evidence file references (`complaint-evidence` bucket) |
| `complaint_responses` | Counter-party responses |
| `complaint_appeals` | Appeals on admin decisions |
| `penalties` | Admin-issued suspensions, restrictions, holds, and permanent bans |
| `payments` | Secure Payment (Sandbox) transactions with `idempotency_key` |
| `payouts` | Simulated worker payouts (`pending` / `released` / `held`) |
| `refunds` | Admin-issued sandbox refunds |
| `notifications` | In-app notification inbox |
| `device_tokens` | Optional FCM device tokens (own-row RLS) |
| `audit_logs` | Server-side audit trail for sensitive actions |

---

## Business Rules (BR-01..BR-15)

| Rule | Description | Enforced In |
| :--- | :--- | :--- |
| **BR-01** | Phone number (+880) is the primary identity; no password reset needed | Supabase Auth + `PhoneLoginScreen` |
| **BR-02** | Role & `account_status` cannot be changed by clients | `enforce_user_immutability()` trigger |
| **BR-03** | NID documents & complaint evidence are stored in private buckets | `identity-documents`, `complaint-evidence` (`public = false`) + signed URLs |
| **BR-04** | Only approved users (`account_status = 'approved'`) can post jobs, book, accept, check in/out, pay, or vote | `assert_active_user()`, RLS policies, `BusinessRuleValidators` |
| **BR-05** | `search_labours` only returns approved labours | `search_labours()` RPC |
| **BR-06** | Chat is private to sender and receiver and linked to a job | `chat_messages` RLS |
| **BR-07** | Booking hours must fall strictly within labour's working hours | `create_booking()` RPC + `BusinessRuleValidators.isWorkHourMatching` |
| **BR-08** | Booking status can only transition via server-side RPCs and is logged | `enforce_booking_status_immutability()` + `booking_status_history` |
| **BR-09** | On-site check-in requires valid 6-digit OTP/QR within booking window (5-attempt lock) | `check_in()` RPC |
| **BR-10** | Skill vote requires completed booking + completed work session; 1 vote per `(customer, labour, skill)` | `cast_skill_vote()` RPC + `skill_votes` unique index |
| **BR-11** | Skill score (`+1` / `-0.5`, floor `0.0`) & badge (`>= 200`) are calculated server-side | `recalculate_labour_skill_score()` RPC |
| **BR-12** | Complaints lock booking to `disputed` and hold payout | `submit_complaint()` + `release_payout_sandbox()` |
| **BR-13** | Penalties require `partial` or `confirmed` complaint decision + reason | `admin_apply_penalty()` RPC |
| **BR-14** | Permanent ban requires >= 3 confirmed serious violations (never IP-based) | `admin_apply_penalty()` RPC |
| **BR-15** | Sandbox payment uses `idempotency_key`; failed payment is never `paid`; clients cannot write payment status | `create_sandbox_payment()` + `enforce_payment_immutability()` |

---

## Running Mobile & Admin Web

- **Mobile App (Android / iOS)**:
  ```bash
  flutter run
  ```
- **Admin Web Portal**:
  ```bash
  flutter run -d chrome -t lib/admin_main.dart
  ```
- **Release Build**:
  In release builds (`kReleaseMode == true`), `DESIGN_PREVIEW` is hard-locked to `false` and `OTP_REQUIRED` is hard-locked to `true` regardless of `.env`.

---

## Known Limitations & Later-Phase Items

- **Secure Payment (Sandbox)**: Payments and payouts are simulated (`No real money is held or moved in this demo`). Real MFS (bKash/Nagad) gateway integration is a later-phase item.
- **SMS OTP**: Demo uses Supabase test phone numbers (`123456`) or debug-only `OTP_REQUIRED=false`. Production requires a live SMS provider (e.g., Twilio).
- **Biometrics & Live GPS**: No biometric authentication is claimed or implemented; live background GPS tracking is a later-phase item.
- **Push Notifications**: In-app notifications work out of the box; FCM push is optional (`FCM_ENABLED=false` by default).

---

## Authentication & Account Recovery

KaajLagbe utilizes passwordless Phone Number Authentication via Supabase SMS OTP:
- **Phone Number as Universal Identity**: In Bangladesh, mobile numbers (+880 prefix) serve as the primary identity key.
- **Account Recovery Built-in**: Because authentication relies entirely on SMS OTP verification, account recovery is intrinsically handled by the phone login flow. If a user changes their device or loses access, re-entering their phone number and verifying the 6-digit OTP restores access to their existing account and profile immediately without needing password reset links or security questions.

---

## Security & Row Level Security (RLS) Immutability

### Immutability Rules
1. **Self-Service Restriction**: Clients can only edit non-sensitive profile fields (`full_name`, `avatar_url`).
2. **Role & Account Status Immutability**: Neither `role` nor `account_status` can be changed client-side. The PostgreSQL trigger `enforce_user_immutability()` blocks non-admin users from updating these columns.
3. **Admin Promotion**: Only administrators (or service role / SQL Editor where `auth.uid() is null`) can elevate user roles or alter verification statuses.

### Manual Verification of RLS in Supabase SQL Editor

You can manually verify that users cannot escalate their privileges by executing the following in the Supabase SQL Editor:

```sql
-- 1. Simulate an authenticated user session
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

-- 2. Attempt to self-promote to 'admin' (MUST FAIL)
update public.users
set role = 'admin'
where id = '00000000-0000-0000-0000-000000000001';
-- Expected Result:
-- ERROR: Unauthorized: Users cannot change their own role.

-- 3. Attempt to approve own account status (MUST FAIL)
update public.users
set account_status = 'approved'
where id = '00000000-0000-0000-0000-000000000001';
-- Expected Result:
-- ERROR: Unauthorized: Users cannot change their own account verification status.

-- 4. Legitimate update of display name (MUST SUCCEED)
update public.users
set full_name = 'Updated Name'
where id = '00000000-0000-0000-0000-000000000001';
-- Expected Result:
-- UPDATE 1

-- 5. Non-admin cannot call review_identity_verification RPC (MUST FAIL)
select public.review_identity_verification(
  (select id from public.identity_verifications limit 1),
  'approved',
  null
);
-- Expected Result:
-- ERROR: Unauthorized: Only administrators can review identity verifications.

-- 6. User cannot insert pre-approved verification (MUST FAIL RLS)
insert into public.identity_verifications (user_id, document_type, document_number, front_path, selfie_path, status)
values ('00000000-0000-0000-0000-000000000001', 'nid', '1234567890', 'a.jpg', 'b.jpg', 'approved');
-- Expected Result:
-- ERROR: new row violates row-level security policy for table "identity_verifications"

-- 7. Duplicate labour skill is rejected & score/badge_active are not client-writable (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
update public.labour_skills set score = 999, badge_active = true where labour_id = '00000000-0000-0000-0000-000000000003';
-- Expected Result:
-- ERROR: Unauthorized: Skill score and badge status are calculated strictly server-side.

-- 8. Verify identity-documents storage bucket is private
select id, public from storage.buckets where id = 'identity-documents';
-- Expected Result: public = false

-- 9. Unapproved user cannot post a job (MUST FAIL RLS)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000005'; -- Nasir (pending_verification)
insert into public.jobs (customer_id, title, skill_id, location, work_date, start_time, end_time, budget)
values (
  '00000000-0000-0000-0000-000000000005',
  'Unauthorized Job',
  (select id from public.skills limit 1),
  'Mirpur',
  current_date + 1,
  '10:00',
  '12:00',
  500
);
-- Expected Result:
-- ERROR: new row violates row-level security policy for table "jobs"

-- 10. search_labours excludes unapproved labours (Nasir must NOT appear)
select labour_id, full_name from public.search_labours();
-- Expected Result: Only Karim Mia and Jamal Hossain (no Nasir Ali)

-- 11. Third-party cannot read chat_messages between Rahim and Karim (MUST RETURN 0 ROWS)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002'; -- Sadia (3rd party)
select * from public.chat_messages;
-- Expected Result: 0 rows returned for messages between Rahim and Karim

-- 12. User cannot send a chat message as someone else (MUST FAIL RLS)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
insert into public.chat_messages (job_id, sender_id, receiver_id, body)
values (
  (select id from public.jobs limit 1),
  '00000000-0000-0000-0000-000000000003', -- impersonating Karim
  '00000000-0000-0000-0000-000000000001',
  'Spoofed message'
);
-- Expected Result:
-- ERROR: new row violates row-level security policy for table "chat_messages"

-- 13. Mismatched work-hour interval is rejected by create_booking (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
select public.create_booking(
  '00000000-0000-0000-0000-000000000003', -- Karim (available 09:00-18:00)
  current_date + 2,
  '19:00'::time,
  '21:00'::time,
  1200
);
-- Expected Result:
-- ERROR: Work-hour mismatch: Requested interval (19:00:00 - 21:00:00) falls outside labour availability (09:00:00 - 18:00:00).

-- 14. Unapproved labour cannot accept booking (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000005'; -- Nasir (pending_verification)
select public.accept_booking((select id from public.bookings where status = 'pending' limit 1));
-- Expected Result:
-- ERROR: Unauthorized: Only the assigned labour can accept this booking. (or Only approved labours can accept bookings.)

-- 15. Client cannot set booking status directly (MUST FAIL RLS / trigger)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
update public.bookings set status = 'confirmed';
-- Expected Result:
-- 0 rows updated (blocked by RLS) or ERROR: Unauthorized: Booking status can only be changed via server-side RPCs.

-- 16. Status changes are logged in booking_status_history
select booking_id, old_status, new_status, changed_by, created_at
from public.booking_status_history
order by created_at desc limit 5;
-- Expected Result: Rows showing pending -> confirmed / cancelled transitions

-- 17. Wrong OTP/QR code fails check_in and creates no work_sessions row
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003'; -- Karim (approved labour)
select public.check_in(
  (select id from public.bookings where status = 'confirmed' limit 1),
  '000000',
  'otp'
);
-- Expected Result: {"ok": false, "error": "Invalid check-in code. 4 attempts remaining.", ...}
-- Confirm no work_sessions row was created. (After 5 failed attempts, check_in locks.)

-- 18. Check-in outside the booking time window fails
-- (For a confirmed booking whose work_date/start_time..end_time is in the future)
select public.check_in(
  (select id from public.bookings where status = 'confirmed' and work_date > current_date limit 1),
  '123456',
  'otp'
);
-- Expected Result:
-- ERROR: Outside booking window: Check-in is only allowed during the scheduled booking hours.

-- 19. Unapproved or unassigned labour cannot check in
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000005'; -- Nasir (pending_verification)
select public.check_in(
  (select id from public.bookings where status = 'confirmed' limit 1),
  '123456',
  'otp'
);
-- Expected Result:
-- ERROR: Unauthorized: Only the assigned labour can check in. (or Only approved labours can check in.)

-- 20. Client cannot insert or update work_sessions directly (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
insert into public.work_sessions (booking_id, labour_id, verified_by_method)
values ((select id from public.bookings limit 1), '00000000-0000-0000-0000-000000000003', 'otp');
-- Expected Result:
-- ERROR: Unauthorized: Work sessions can only be created or updated via server-side RPCs.

-- 21. Vote without a completed verified booking is rejected (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
select public.cast_skill_vote(
  (select id from public.bookings where status <> 'completed' limit 1),
  (select id from public.skills where name = 'Electrician' limit 1),
  'positive'
);
-- Expected Result:
-- ERROR: Booking not completed: You can only vote after the booking is completed.

-- 22. Duplicate vote by same customer for same (labour, skill) is rejected (MUST FAIL)
-- After Rahim votes once for Karim's Electrician skill on a completed booking:
select public.cast_skill_vote(
  (select id from public.bookings where status = 'completed' limit 1),
  (select id from public.skills where name = 'Electrician' limit 1),
  'positive'
);
-- Expected Result on 2nd call:
-- ERROR: Duplicate vote: You have already rated this worker for this skill.

-- 23. Server-side score recalculation & audit log check
select score, badge_active from public.labour_skills
where labour_id = '00000000-0000-0000-0000-000000000003';
select action, target_type, metadata from public.audit_logs
where action = 'skill_score_recalculated' order by created_at desc limit 5;

-- 24. Complaint requires a valid own booking (MUST FAIL for unrelated user)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002'; -- Sadia (not in Rahim/Karim booking)
select public.submit_complaint(
  (select id from public.bookings where customer_id = '00000000-0000-0000-0000-000000000001' limit 1),
  'poor_quality',
  'Unauthorized complaint'
);
-- Expected Result:
-- ERROR: Unauthorized: You can only file a complaint for your own booking.

-- 25. Third party cannot read complaints (MUST RETURN 0 ROWS)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002'; -- Sadia
select * from public.complaints where complainant_id = '00000000-0000-0000-0000-000000000001';
-- Expected Result: 0 rows returned

-- 26. Non-admin cannot issue complaint decision (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
select public.admin_issue_decision(
  (select id from public.complaints limit 1),
  'confirmed',
  'Self decision'
);
-- Expected Result:
-- ERROR: Unauthorized: Only administrators can issue complaint decisions.

-- 27. No penalty without confirmed or partial complaint decision (MUST FAIL for no_violation)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000006'; -- Admin
select public.admin_apply_penalty(
  (select id from public.complaints where decision = 'no_violation' limit 1),
  '00000000-0000-0000-0000-000000000003',
  'temporary_suspension',
  'Should fail on no_violation'
);
-- Expected Result:
-- ERROR: Invalid complaint decision: Penalties require a partial or confirmed complaint decision.

-- 28. Permanent ban requires at least 3 confirmed violations (MUST FAIL with < 3)
select public.admin_apply_penalty(
  (select id from public.complaints where decision = 'confirmed' limit 1),
  '00000000-0000-0000-0000-000000000003',
  'permanent_ban',
  'Attempting ban with fewer than 3 confirmed violations'
);
-- Expected Result:
-- ERROR: Permanent ban requires at least 3 confirmed serious violations for this user.

-- 29. Non-admin cannot apply or lift penalties (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
select public.admin_apply_penalty(
  (select id from public.complaints where decision in ('partial','confirmed') limit 1),
  '00000000-0000-0000-0000-000000000003',
  'booking_restriction',
  'Non-admin attempt'
);
-- Expected Result:
-- ERROR: Unauthorized: Only administrators can apply penalties.

-- 30. Suspended user cannot book, accept, post job, check in, or vote (MUST FAIL)
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003'; -- Suppose suspended
select public.accept_booking((select id from public.bookings where status = 'pending' limit 1));
-- Expected Result:
-- ERROR: Unauthorized: Only approved labours can accept bookings.

-- 31. Lifting a penalty restores account_status = 'approved' and is audited
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000006'; -- Admin
select public.admin_lift_penalty(
  (select id from public.penalties where status = 'active' limit 1),
  'Appeal approved after verification'
);
select action, target_type, metadata from public.audit_logs
where action in ('admin_apply_penalty', 'admin_lift_penalty')
order by created_at desc limit 5;

-- 32. Failed sandbox payment is never marked paid (MUST HAVE status = 'failed')
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001'; -- Rahim
select status, provider_ref from public.create_sandbox_payment(
  (select id from public.bookings where customer_id = '00000000-0000-0000-0000-000000000001' limit 1),
  'sql-check-fail-1',
  'bkash',
  'failed'
);
-- Expected Result: status = 'failed' (never 'paid')

-- 33. Duplicate payment prevented (same idempotency_key returns existing row; new key on paid booking fails)
select id, status from public.create_sandbox_payment(
  (select id from public.bookings where customer_id = '00000000-0000-0000-0000-000000000001' limit 1),
  'sql-check-ok-1',
  'bkash',
  'success'
);
select id, status from public.create_sandbox_payment(
  (select id from public.bookings where customer_id = '00000000-0000-0000-0000-000000000001' limit 1),
  'sql-check-ok-1', -- duplicate key returns exact same payment id
  'bkash',
  'success'
);
select public.create_sandbox_payment(
  (select id from public.bookings where customer_id = '00000000-0000-0000-0000-000000000001' limit 1),
  'sql-check-ok-2', -- new key for same paid booking MUST FAIL
  'bkash',
  'success'
);
-- Expected Result on 3rd call:
-- ERROR: Duplicate payment: A payment already exists for this booking.

-- 34. Payout is held during active dispute
select status, hold_reason from public.release_payout_sandbox(
  (select booking_id from public.complaints where status in ('open', 'under_review', 'appealed') limit 1)
);
-- Expected Result: status = 'held'

-- 35. Client cannot write payment or payout status directly (MUST FAIL)
update public.payments set status = 'paid' where customer_id = '00000000-0000-0000-0000-000000000001';
-- Expected Result:
-- 0 rows updated (blocked by RLS) or ERROR: Unauthorized: Payment and payout records can only be modified via server-side RPCs.

-- 36. Suspended / banned user is blocked by assert_active_user() across all marketplace RPCs
-- (create_booking, accept_booking, reject_booking, check_in, check_out, cast_skill_vote, create_sandbox_payment, jobs insert).
-- Note: submit_complaint remains allowed for suspended users on their own bookings.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003'; -- Suppose suspended
select public.assert_active_user();
-- Expected Result:
-- ERROR: Unauthorized: Account status (suspended) is not active/approved.
```

---

## Getting Started

### Prerequisites
- Flutter SDK 3.47+
- Dart SDK 3.13+

### Setup
1. Clone the repository:
   ```bash
   git clone https://github.com/apurba4u/kaajlagbe.git
   cd kaajlagbe
   ```
2. Install dependencies:
   ```bash
   flutter pub get
   ```
3. Copy environment configuration:
   ```bash
   cp .env.example .env
   ```
4. Run the app:
   ```bash
   flutter run
   ```

---

## Quick Setup After Restoring Supabase

Follow this concise, numbered checklist whenever you restore or connect a fresh Supabase project:

1. **Run Database Bootstrap**:
   - Open Supabase Dashboard -> **SQL Editor**.
   - Paste and run the entire contents of `supabase/dev_setup_all.sql`.
   - This idempotent script creates all schemas, triggers, RLS policies, storage buckets (`avatars` public and `identity-documents` private), skills, and pre-seeds the 6 demo accounts. Check the verification output at the bottom.

2. **Enable Phone Authentication & Test Numbers**:
   - Navigate to **Authentication** -> **Providers** -> **Phone**.
   - Toggle **Enable Phone provider** to ON.
   - Under **Test phone numbers**, paste:
     ```text
     8801700000001=123456,8801700000002=123456,8801800000001=123456,8801800000002=123456,8801800000003=123456,8801900000001=123456
     ```
   - Click **Save**. (Test OTP for all accounts is `123456`).

3. **Enable Email Provider (for Dev Fast-Login)**:
   - Navigate to **Authentication** -> **Providers** -> **Email**.
   - Toggle **Enable Email provider** to ON.
   - Toggle **Confirm email** to OFF.
   - Click **Save**.

4. **Set Local `.env` Configuration**:
   - In your local `.env` file, configure your Supabase project credentials:
     ```env
     SUPABASE_URL=https://<your-project-ref>.supabase.co
     SUPABASE_ANON_KEY=<your-anon-key>
     OTP_REQUIRED=true
     DESIGN_PREVIEW=false
     ```

5. **Perform Full Restart**:
   - Stop any currently running instance and launch the app:
     ```bash
     flutter run
     ```
   - Observe the startup self-check banner on the phone login screen (it should show `OK`).

6. **Demo Accounts Matrix (Phone to Type in App)**:

| Role | Phone (Type in App) | Full Phone | Name | What to Demo |
| :--- | :--- | :--- | :--- | :--- |
| **Customer** | `1700000001` | `+8801700000001` | Rahim Uddin | Approved Customer, booking workers, posting jobs, reviews. |
| **Customer #2** | `1700000002` | `+8801700000002` | Sadia Akter | Approved Customer #2, multi-user bookings and chat simulation. |
| **Labour #1** | `1800000001` | `+8801800000001` | Karim Mia | Master Electrician, Plumber, Painter. Mirpur service area, ৳600/hr. |
| **Labour #2** | `1800000002` | `+8801800000002` | Jamal Hossain | Cleaner, Gardener. Dhanmondi area, ৳400/hr. |
| **Labour #3** | `1800000003` | `+8801800000003` | Nasir Ahmed | **Pending Verification Demo**: Shows pending verification status screen. |
| **Admin** | `1900000001` | `+8801900000001` | KaajLagbe Admin | **Admin Web Portal**: Dedicated admin account for Flutter Web Admin Panel (`lib/admin_main.dart`). |
---

## Re-enabling OTP & Dev Mode Fast Login

During development and testing, sending real SMS OTPs can consume credits or encounter third-party rate limits. KaajLagbe provides an environment toggle with a strict compile-time release guard:

### 1. The `OTP_REQUIRED` Configuration
In `.env`:
```env
# Set to false to enable OTP skip in local debug builds
OTP_REQUIRED=true
```

- **Default Value**: `true` (standard SMS OTP verification active).
- **Release Guard (`kReleaseMode`)**: In release builds (e.g., `flutter build apk --release` or `flutter build web --release`), `EnvConfig.otpRequired` evaluates strictly to `true` regardless of `.env`. The dev-mode bypass code throws an `UnsupportedError` if invoked in release mode.

### 2. How Dev-Mode Fast Login Works
When `OTP_REQUIRED=false` in debug mode:
1. The Phone Login screen displays a visible `DEV MODE: OTP skipped` banner.
2. A fast-action button `Continue without OTP (dev mode)` appears below the standard OTP button.
3. Tapping it generates a deterministic dev identity (`dev_<cleanedDigits>@kaajlagbe.local`) and authenticates via Supabase Auth without sending SMS.
4. Supabase's `handle_new_auth_user()` database trigger extracts the phone number and metadata, auto-populating `public.users` with default `pending_verification` status and enforcing all standard Row Level Security (RLS) constraints.

### 3. Supabase Requirements for Dev-Mode Fast Login
If using `OTP_REQUIRED=false`:
- Navigate to **Authentication** -> **Providers** -> **Email** in the Supabase Dashboard.
- Ensure **Email provider** is **Enabled**.
- Ensure **Confirm email** is **Disabled** (so test accounts can log in immediately).

### 4. How to Re-Enable Strict SMS OTP
To return to full SMS OTP behavior at any time:
1. In `.env`, set `OTP_REQUIRED=true` (or remove the line to restore default `true`).
2. Restart the application.
3. Configure your SMS provider (Twilio / MessageBird) or add test phone numbers under **Authentication** -> **Providers** -> **Phone** in Supabase.

---

## Demo Accounts (Dev / Testing Seed)

To rapidly test and demo all platform personas without requiring live SMS or manual registration, a dedicated seed script is provided at `supabase/seed/demo_users.sql`.

> [!CAUTION]
> **DEV/DEMO ONLY**: Never run `supabase/seed/demo_users.sql` in production environments.

### How to Run the Seed Script
1. Open your Supabase Project Dashboard -> **SQL Editor**.
2. Paste the contents of `supabase/seed/demo_users.sql` and click **Run**.
3. In your local `.env` file, set `OTP_REQUIRED=false` for instant dev login, OR keep `OTP_REQUIRED=true` and configure Supabase Test Phone Numbers below.
4. Launch the KaajLagbe app, tap any **Quick-Fill Chip** on the phone screen (or type the 10-digit number), and either tap **"Continue without OTP (dev mode)"** or tap **"Send OTP"** (entering `123456`).

### Supabase Phone OTP Test Numbers Setup
To test the real SMS OTP verification screens without consuming SMS credits or triggering carrier rate limits:
1. Open your Supabase Project Dashboard.
2. Navigate to **Authentication** -> **Providers** -> **Phone**.
3. Under **Test phone numbers**, paste the following test-number mapping string:
   ```text
   8801700000001=123456, 8801700000002=123456, 8801800000001=123456, 8801800000002=123456, 8801800000003=123456, 8801900000001=123456
   ```
4. Click **Save**.
5. Test OTP for all 6 accounts is `123456`. When verified, Supabase immediately authenticates the user into their pre-seeded profile because `auth.users.phone` is stored as `880XXXXXXXXXX` (without `+`) with `phone_confirmed_at = now()`.

### Seeded Persona Matrix

| Role | Phone (Type in App) | Full Phone | Name | What to Demo |
| :--- | :--- | :--- | :--- | :--- |
| **Customer** | `1700000001` | `+8801700000001` | Rahim Uddin | Approved Customer, booking workers, posting jobs, reviews. |
| **Customer #2** | `1700000002` | `+8801700000002` | Sadia Akter | Approved Customer #2, multi-user bookings and chat simulation. |
| **Labour #1** | `1800000001` | `+8801800000001` | Karim Mia | Master Electrician (Score: 245.5, Active Badge), Plumber (Score: 212, Active Badge), Painter (Score: 146.5). Mirpur service area, ৳600/hr. |
| **Labour #2** | `1800000002` | `+8801800000002` | Jamal Hossain | Cleaner (Score: 120), Gardener (Score: 205, Active Badge). Dhanmondi area, ৳400/hr. |
| **Labour #3** | `1800000003` | `+8801800000003` | Nasir Ahmed | **Pending Verification Demo**: Moving Helper & Carpenter. Shows pending verification status screen; used to demo Admin approval flow. |
| **Admin** | `1900000001` | `+8801900000001` | KaajLagbe Admin | **Admin Web Portal**: Dedicated admin account for logging into the Flutter Web Admin Panel (`lib/admin_main.dart`), reviewing NIDs, and approving/rejecting verifications. |

> [!NOTE]
> The Admin account (`1900000001`) is specifically intended for the Flutter Web Admin Panel built in Phase 3 Task 3.4.

---

## Localization (Bangla & English)

KaajLagbe features complete, first-class bilingual localization (Bangla default, `bn`, and English, `en`).

### Core Rules for Developers
1. **Mandatory Dual-ARB Updates**: Every new user-facing string (labels, buttons, validation errors, dialogs, banners) MUST be added to BOTH `lib/l10n/app_bn.arb` and `lib/l10n/app_en.arb`. Never hardcode user-facing strings in UI widgets.
2. **Never Mix Languages**: Bilingual slash labels (such as "ওটিপি পাঠান / Send OTP") are strictly forbidden. Use `AppLocalizations.of(context)!.sendOtp` so the UI cleanly renders in the selected language.
3. **Brand Name Immutability**: The brand name **KaajLagbe** must always remain in English across both languages.
4. **Numeral & Currency Formatting**:
   - In Bangla mode, display numbers (scores, timers, countdowns, badges) use Bengali numerals (`০-৯`).
   - Currency is formatted with the Bangladeshi Taka symbol `৳` (e.g. `৳ ৬০০`).
   - Phone and OTP input fields accept both Bengali (`০-৯`) and ASCII (`0-9`) characters and normalize them to ASCII before submitting to Supabase.
5. **Shared Language Toggle**: Use the reusable `LanguageTogglePill` (`lib/core/presentation/widgets/language_toggle_button.dart`) in top app bars, or the interactive language selector in Profile & Settings. Both immediately update the app-wide `localeProvider` and persist the choice in `shared_preferences`.
6. **Font Fallback**: All typography uses `AppTextStyles` configured with GoogleFonts Plus Jakarta Sans and graceful fallbacks for Bengali glyphs (`Noto Sans Bengali`, `Hind Siliguri`, `sans-serif`).

---

## Design Preview Mode

KaajLagbe includes a flag-controlled **Design Preview Mode** that allows reviewers, designers, and developers to explore all built screens, user personas, and status variants without going through SMS OTP or requiring a Supabase backend.

### Key Capabilities
- **Auth Bypass**: When enabled, the app skips login and directly opens the **Design Preview Hub**.
- **Role & Persona Switcher**: Switch on the fly between **Customer** (Rahim, Sadia), **Labour** (Karim, Jamal, Nasir), and **Admin** personas.
- **In-Memory Data**: All repositories (Auth, Labour, Verification) use deterministic in-memory mock data matching `supabase/seed/demo_users.sql` with zero Supabase network requests.
- **Document Verification States**: Direct preview of unsubmitted, pending review, approved, and rejected National ID verification states.
- **Floating Hub Navigation**: Every previewed screen displays a persistent floating **Hub** button to quickly return to the screen index.
- **Production Guard**: Hard-locked to `false` in release builds (`kReleaseMode == true`).

### How to Run in Design Preview Mode

**Option 1: Via `.env` file**
1. In your local `.env` file, set:
   ```env
   DESIGN_PREVIEW=true
   ```
2. Launch the app normally:
   ```bash
   flutter run
   ```

**Option 2: Via Command-line `--dart-define`**
```bash
flutter run --dart-define=DESIGN_PREVIEW=true
```

### Returning to Normal Authentication Mode
To re-enable standard SMS OTP phone login:
```env
DESIGN_PREVIEW=false
```

---

## FCM Setup (Optional)

In-app notifications work out of the box via Supabase (`public.notifications`). Push notifications via Firebase Cloud Messaging (FCM) are **optional** and disabled by default (`FCM_ENABLED=false` in `.env`).

1. **Client Firebase Config (never committed — already in `.gitignore`)**:
   - Android: Place `google-services.json` in `android/app/google-services.json`.
   - iOS: Place `GoogleService-Info.plist` in `ios/Runner/GoogleService-Info.plist`.
   - Enable in `.env`: `FCM_ENABLED=true`.
2. **Server-Side Edge Function & Webhook**:
   - Deploy `supabase/functions/send-fcm-notification/index.ts` via Supabase CLI:
     ```bash
     supabase functions deploy send-fcm-notification
     supabase secrets set FCM_PROJECT_ID=<your-firebase-project-id> FCM_ACCESS_TOKEN=<oauth2-token>
     ```
   - In Supabase Dashboard -> **Database** -> **Webhooks**, create a webhook on `public.notifications` **INSERT** events targeting the `send-fcm-notification` Edge Function.
   - Do **not** commit `google-services.json`, `GoogleService-Info.plist`, `firebase_options.dart`, or service account JSON files.




