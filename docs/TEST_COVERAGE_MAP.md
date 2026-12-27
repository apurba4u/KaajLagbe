# KaajLagbe End-to-End Checklist & Acceptance Test Coverage Map (TC-01..TC-15)

## End-to-End Happy Path Manual Script
1. **Register & Verify**: Sign in with phone `+8801800000003` (Nasir), submit NID + selfie on Identity Verification screen; sign into Admin Web (`+8801900000001`), open **Verification Desk**, approve Nasir.
2. **Labour Profile & Availability**: Sign in as Labour (`+8801800000001` Karim), verify skills, hourly rate (৳600), and working hours (`09:00–18:00`).
3. **Post Job & Search**: Sign in as Customer (`+8801700000001` Rahim), post an Electrician job (`10:00–12:00`), search workers, confirm only approved labours appear and badges reflect score >= 200.
4. **Chat & Book**: Open labour profile, send job-linked chat message, request booking (`10:00–12:00`, within `09:00–18:00`).
5. **Accept, Check-In & Check-Out**: Labour accepts booking -> views 6-digit OTP/QR -> checks in on-site -> checks out (`completed`).
6. **Secure Payment (Sandbox)**: Customer opens **Secure Payment (Sandbox)** -> reviews agreed amount -> simulates success -> payout moves from `pending` to `released` once completed without open dispute.
7. **Vote & Score/Badge**: Customer casts positive skill vote -> `labour_skills.score` increases by `+1.0` (`-0.5` for negative, floored at `0.0`), badge activates at `>= 200`.
8. **Complaint, Admin Decision & Penalty**: File complaint -> Admin issues `partial`/`confirmed` decision -> applies penalty -> user sees reason/end date/appeal on `AccountStatusScreen` -> Admin reviews appeal or lifts penalty.

---

## Acceptance Test Coverage Map (TC-01..TC-15)

| Test ID | Scenario | Automated Test(s) | Manual / SQL Check |
| :--- | :--- | :--- | :--- |
| **TC-01** | Phone OTP Login & Session Persistence | `test/features/auth/phone_login_test.dart`, `test/core/auth_error_resolver_test.dart` | README Quick Setup Steps 2–5 |
| **TC-02** | Role Selection & Immutability | `test/features/auth/role_selection_test.dart`, `test/features/auth/auth_security_and_permissions_test.dart` | README SQL Checks #1–#4 |
| **TC-03** | NID Identity Verification & Private Bucket | `test/features/verification/identity_verification_test.dart`, `test/security/phase3_security_test.dart` | README SQL Checks #5–#8 |
| **TC-04** | Admin Web Portal & Verification Desk | `test/features/admin/admin_portal_test.dart` | Admin Web `lib/admin_main.dart` |
| **TC-05** | Labour Profile, Skills & Availability | `test/features/labour/labour_profile_setup_test.dart`, `test/features/labour/labour_profile_view_test.dart` | README SQL Check #7 |
| **TC-06** | Job Posting & Worker Search Filtering | `test/features/job/job_posting_test.dart`, `test/features/customer/worker_search_test.dart` | README SQL Checks #9–#10 |
| **TC-07** | Job-Linked Real-Time Chat Privacy | `test/features/chat/chat_agreement_test.dart`, `test/security/phase4_security_test.dart` | README SQL Checks #11–#12 |
| **TC-08** | Work-Hour Matching & Booking Lifecycle | `test/features/booking/booking_request_test.dart`, `test/security/phase5_security_test.dart` | README SQL Checks #13–#16 |
| **TC-09** | On-Site QR/OTP Check-In & Check-Out | `test/features/job/on_site_checkin_timer_test.dart` | README SQL Checks #17–#20 |
| **TC-10** | Verified Skill Voting & Score/Badge (>=200) | `test/core/business_rule_validators_test.dart`, `test/security/phase6_voting_test.dart` | README SQL Checks #21–#23 |
| **TC-11** | Complaints, Evidence & Admin Mediation | `test/features/dispute/dispute_submission_test.dart`, `test/security/phase7_complaints_test.dart` | README SQL Checks #24–#26 |
| **TC-12** | Penalties, Suspension, 3-Violation Ban & Appeal | `test/features/dispute/penalties_test.dart`, `test/security/phase8_suspension_audit_test.dart` | README SQL Checks #27–#31, #36 |
| **TC-13** | Secure Payment (Sandbox), Idempotency & Payout Hold | `test/features/payment/secure_payment_test.dart`, `test/features/payment/payment_sandbox_test.dart` | README SQL Checks #32–#35 |
| **TC-14** | In-App Notifications & Optional FCM Fallback | `test/features/notifications/notifications_test.dart` | README "FCM Setup (Optional)" |
| **TC-15** | Bilingual Localization (BN/EN), 320px Layout & Retry Safety | `test/core/localization_test.dart`, `test/core/network_retry_safety_test.dart`, `test/integration/end_to_end_happy_path_test.dart` | Toggle BN/EN in AppBar |
