# KaajLagbe — Final Presentation & Demo Guide

## 1. Recommended Demo Order (Accounts & Screens)

Keep `.env` set to `OTP_REQUIRED=true` (with Supabase Test Phone Numbers) or `OTP_REQUIRED=false` (debug dev-skip), and `DESIGN_PREVIEW=false` for live Supabase demo (or `DESIGN_PREVIEW=true` for offline UI walkthrough).

1. **Phone Login & Bilingual Toggle (`1700000001` — Rahim Uddin, Customer)**
   - Show Bangla/English toggle in the AppBar and Bengali digits (`০-৯`) in Bangla mode.
2. **Identity Verification & Pending Demo (`1800000003` — Nasir Ahmed, Pending Labour)**
   - Show `AccountStatusScreen` blocking marketplace access until admin approval.
3. **Admin Web Portal (`lib/admin_main.dart`, `1900000001` — KaajLagbe Admin)**
   - Open **Verification Desk**, view private NID signed URL, and approve Nasir.
   - Show **Complaints**, **Penalties**, and **Payments** desks.
4. **Labour Profile & Availability (`1800000001` — Karim Mia)**
   - Show skills, verified badges (score >= 200), hourly rate (৳600), and working hours (`09:00–18:00`).
5. **Customer Job Post, Search, Chat & Booking (`1700000001` — Rahim)**
   - Post a job -> search workers -> open Karim's profile -> send chat message -> book `10:00–12:00` (matches `09:00–18:00`).
6. **On-Site QR/OTP Check-In & Check-Out**
   - Customer views 6-digit OTP/QR -> Labour checks in -> work timer runs -> Labour checks out (`completed`).
7. **Secure Payment (Sandbox)**
   - Show `"No real money is held or moved in this demo."`
   - Demonstrate `Simulate Failure` (stays `failed`) -> `Simulate Success` (`paid`) -> `Release Payout (Sandbox)` (`released`, or `held` if disputed).
8. **Skill Voting & Score/Badge Update**
   - Customer votes `+1` on the completed booking -> score updates server-side.
9. **Dispute, Penalty & Appeal**
   - File complaint -> Admin issues `partial` decision -> applies temporary suspension -> suspended user sees reason, end date, and **Appeal** button.

---

## 2. Likely Panel / Teacher Questions & Short Answers

- **Q1: Why is `account_status` / `role` / `score` enforced in PostgreSQL instead of Flutter?**
  - **A**: Client code can be tampered with. Triggers (`enforce_user_immutability`, `enforce_payment_immutability`) and `SECURITY DEFINER` RPCs (`assert_active_user`, `cast_skill_vote`, `admin_apply_penalty`) ensure business rules and permissions hold even against direct API calls.
- **Q2: Is real money processed or held by KaajLagbe?**
  - **A**: No. Payment is a **Secure Payment (Sandbox)** simulation with idempotency keys, failure handling, dispute payout holds, and admin refunds. No real funds are held or moved.
- **Q3: How do you prevent double-charging on network retries?**
  - **A**: Every payment attempt sends a unique `idempotency_key` (`payments.idempotency_key UNIQUE`), and the UI disables the Pay button while in-flight. Retrying with the same key returns the existing payment row.
- **Q4: Can an admin permanently ban a user on a single complaint or IP address?**
  - **A**: No. `admin_apply_penalty` enforces `>= 3` confirmed serious violations before allowing `permanent_ban`, requires a reason, logs to `audit_logs`, and never bans by IP address.
- **Q5: Are `DESIGN_PREVIEW` and `OTP_REQUIRED=false` safe in production?**
  - **A**: Yes. Both are compile-time guarded by `kReleaseMode`: in release builds, `EnvConfig.designPreview` is always `false` and `EnvConfig.otpRequired` is always `true`.
- **Q6: How are NID documents and complaint evidence protected?**
  - **A**: Both `identity-documents` and `complaint-evidence` storage buckets are private (`public = false`) with RLS policies restricting access to the owner/participants and admins via short-lived signed URLs.
