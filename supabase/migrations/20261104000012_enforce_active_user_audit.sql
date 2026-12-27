-- ==============================================================================
-- Migration: 20261104000012_enforce_active_user_audit.sql
-- Description: Task F1 Suspension enforcement audit:
--   1. Shared helper public.assert_active_user() that auto-lifts expired
--      temporary suspensions and rejects any non-approved user
--      (pending_verification, rejected, suspended, permanently_banned).
--   2. Enforces assert_active_user() in check_out(p_booking_id) which previously
--      lacked an account_status check.
--   3. Policy note: submit_complaint intentionally remains accessible to
--      suspended users on their own bookings so they can report issues or
--      dispute unfair treatment; all marketplace actions (jobs insert,
--      create_booking, accept_booking, reject_booking, check_in, check_out,
--      cast_skill_vote, create_sandbox_payment) require account_status = 'approved'.
-- ==============================================================================

-- 1. Shared helper: assert_active_user()
create or replace function public.assert_active_user()
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_status text;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  -- Auto-lift expired temporary suspensions before checking status
  v_status := public.refresh_my_account_status();

  if v_status is distinct from 'approved' then
    raise exception 'Unauthorized: Account status (%) is not active/approved.', coalesce(v_status, 'unknown');
  end if;

  return v_user_id;
end;
$$;

-- 2. Re-create check_out(p_booking_id) with assert_active_user() enforcement
create or replace function public.check_out(p_booking_id uuid)
returns public.work_sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid;
  v_booking public.bookings;
  v_session public.work_sessions;
begin
  v_user_id := public.assert_active_user();

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  select * into v_session
  from public.work_sessions
  where booking_id = p_booking_id
    and labour_id = v_user_id
    and status = 'active';

  if v_session.id is null then
    raise exception 'No active work session found for this booking.';
  end if;

  perform set_config('app.booking_rpc', 'true', true);

  update public.work_sessions
  set checkout_at = now(),
      status = 'completed'
  where id = v_session.id
  returning * into v_session;

  update public.bookings
  set status = 'completed'
  where id = p_booking_id;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_booking.customer_id,
    'Work Completed',
    'Your worker has checked out and completed the job.',
    'work_checkout',
    jsonb_build_object('booking_id', p_booking_id, 'session_id', v_session.id)
  );

  return v_session;
end;
$$;
