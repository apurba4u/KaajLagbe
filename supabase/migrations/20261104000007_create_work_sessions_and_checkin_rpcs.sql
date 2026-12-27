-- ==============================================================================
-- Migration: 20261104000007_create_work_sessions_and_checkin_rpcs.sql
-- Description: Phase 5 part 2 backend: work_sessions, booking_checkin_codes
--   (customer-only OTP & QR payload), server-side code generation on confirm,
--   check_in & check_out RPCs with 5-attempt lockout, time-window enforcement,
--   and strict RLS / immutability triggers.
-- ==============================================================================

-- 1. Work Sessions Table
create table if not exists public.work_sessions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references public.bookings(id) on delete cascade,
  labour_id uuid not null references public.users(id) on delete cascade,
  checkin_at timestamptz not null default now(),
  checkout_at timestamptz,
  verified_by_method text not null check (verified_by_method in ('qr', 'otp')),
  status text not null default 'active' check (status in ('active', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (checkout_at is null or checkout_at >= checkin_at)
);

create index if not exists idx_work_sessions_booking on public.work_sessions(booking_id);
create index if not exists idx_work_sessions_labour on public.work_sessions(labour_id);

drop trigger if exists set_work_sessions_updated_at on public.work_sessions;
create trigger set_work_sessions_updated_at
  before update on public.work_sessions
  for each row execute function public.handle_updated_at();

alter table public.work_sessions enable row level security;

drop policy if exists "Booking participants can view work sessions" on public.work_sessions;
create policy "Booking participants can view work sessions"
  on public.work_sessions for select
  using (
    labour_id = auth.uid()
    or exists (
      select 1 from public.bookings b
      where b.id = booking_id
        and b.customer_id = auth.uid()
    )
  );

drop policy if exists "Admins can view all work sessions" on public.work_sessions;
create policy "Admins can view all work sessions"
  on public.work_sessions for select
  using (public.is_admin());

-- Immutability trigger on work_sessions: clients cannot insert/update directly
create or replace function public.enforce_work_session_immutability()
returns trigger
language plpgsql
as $$
begin
  if auth.uid() is not null and current_setting('app.booking_rpc', true) is distinct from 'true' then
    raise exception 'Unauthorized: Work sessions can only be created or updated via server-side RPCs.';
  end if;
  return new;
end;
$$;

drop trigger if exists check_work_session_immutability on public.work_sessions;
create trigger check_work_session_immutability
  before insert or update on public.work_sessions
  for each row execute function public.enforce_work_session_immutability();

-- 2. Customer-Only Check-In Codes Table (OTP + QR payload)
create table if not exists public.booking_checkin_codes (
  booking_id uuid primary key references public.bookings(id) on delete cascade,
  otp_code text not null,
  qr_payload text not null,
  failed_attempts int not null default 0,
  max_attempts int not null default 5,
  created_at timestamptz not null default now()
);

alter table public.booking_checkin_codes enable row level security;

-- Only the booking's customer (or admin) can view the OTP / QR payload
drop policy if exists "Customers can view own booking checkin code" on public.booking_checkin_codes;
create policy "Customers can view own booking checkin code"
  on public.booking_checkin_codes for select
  using (
    exists (
      select 1 from public.bookings b
      where b.id = booking_id
        and b.customer_id = auth.uid()
    )
  );

drop policy if exists "Admins can view all booking checkin codes" on public.booking_checkin_codes;
create policy "Admins can view all booking checkin codes"
  on public.booking_checkin_codes for select
  using (public.is_admin());

-- 3. Server-Side OTP & QR Generation Trigger when booking becomes 'confirmed'
create or replace function public.generate_booking_checkin_code()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_otp text;
  v_qr text;
begin
  if new.status = 'confirmed' and (tg_op = 'INSERT' or old.status is distinct from 'confirmed') then
    v_otp := lpad((floor(random() * 900000)::int + 100000)::text, 6, '0');
    v_qr := 'KAAJLAGBE:CHECKIN:' || new.id::text || ':' || v_otp;

    insert into public.booking_checkin_codes (booking_id, otp_code, qr_payload, failed_attempts)
    values (new.id, v_otp, v_qr, 0)
    on conflict (booking_id) do update
      set otp_code = excluded.otp_code,
          qr_payload = excluded.qr_payload,
          failed_attempts = 0;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_generate_booking_checkin_code on public.bookings;
create trigger trg_generate_booking_checkin_code
  after insert or update of status on public.bookings
  for each row execute function public.generate_booking_checkin_code();

-- 4. RPC: get_booking_checkin_code (Customer-only helper)
create or replace function public.get_booking_checkin_code(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_booking public.bookings;
  v_code public.booking_checkin_codes;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_booking.customer_id <> v_user_id then
    raise exception 'Unauthorized: Only the customer can view the check-in code.';
  end if;

  select * into v_code
  from public.booking_checkin_codes
  where booking_id = p_booking_id;

  if v_code.booking_id is null then
    return null;
  end if;

  return jsonb_build_object(
    'booking_id', v_code.booking_id,
    'otp_code', v_code.otp_code,
    'qr_payload', v_code.qr_payload,
    'failed_attempts', v_code.failed_attempts,
    'max_attempts', v_code.max_attempts
  );
end;
$$;

-- 5. RPC: check_in(p_booking_id, p_code, p_method)
create or replace function public.check_in(
  p_booking_id uuid,
  p_code text,
  p_method text default 'otp'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_user_status text;
  v_booking public.bookings;
  v_code public.booking_checkin_codes;
  v_now_local timestamp;
  v_clean_code text;
  v_session public.work_sessions;
  v_remaining int;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_method not in ('qr', 'otp') then
    raise exception 'Invalid verification method: Must be qr or otp.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_booking.labour_id <> v_user_id then
    raise exception 'Unauthorized: Only the assigned labour can check in.';
  end if;

  select account_status into v_user_status
  from public.users
  where id = v_user_id and role = 'labour';

  if v_user_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved labours can check in.';
  end if;

  if v_booking.status <> 'confirmed' then
    raise exception 'Invalid booking status: Check-in requires a confirmed booking.';
  end if;

  -- Enforce booking date & time window in Asia/Dhaka local time
  v_now_local := timezone('Asia/Dhaka', now())::timestamp;
  if not (v_now_local <@ v_booking.booking_range) then
    raise exception 'Outside booking window: Check-in is only allowed during the scheduled booking hours.';
  end if;

  select * into v_code
  from public.booking_checkin_codes
  where booking_id = p_booking_id;

  if v_code.booking_id is null then
    raise exception 'Check-in code not initialized for this booking.';
  end if;

  if v_code.failed_attempts >= v_code.max_attempts then
    raise exception 'Too many failed check-in attempts. Check-in is locked for this booking.';
  end if;

  v_clean_code := trim(coalesce(p_code, ''));

  if not (
    (p_method = 'otp' and v_clean_code = v_code.otp_code)
    or (p_method = 'qr' and (v_clean_code = v_code.qr_payload or v_clean_code = v_code.otp_code))
  ) then
    update public.booking_checkin_codes
    set failed_attempts = failed_attempts + 1
    where booking_id = p_booking_id
    returning (max_attempts - failed_attempts) into v_remaining;

    return jsonb_build_object(
      'ok', false,
      'error', 'Invalid check-in code. ' || greatest(v_remaining, 0)::text || ' attempts remaining.',
      'attempts_remaining', greatest(v_remaining, 0)
    );
  end if;

  perform set_config('app.booking_rpc', 'true', true);

  insert into public.work_sessions (
    booking_id,
    labour_id,
    checkin_at,
    verified_by_method,
    status
  )
  values (
    p_booking_id,
    v_user_id,
    now(),
    p_method,
    'active'
  )
  returning * into v_session;

  update public.bookings
  set status = 'in_progress'
  where id = p_booking_id;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_booking.customer_id,
    'Worker Checked In',
    'Your worker has checked in and started the job.',
    'work_checkin',
    jsonb_build_object('booking_id', p_booking_id, 'session_id', v_session.id)
  );

  return jsonb_build_object(
    'ok', true,
    'session', to_jsonb(v_session)
  );
end;
$$;

-- 6. RPC: check_out(p_booking_id)
create or replace function public.check_out(p_booking_id uuid)
returns public.work_sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_booking public.bookings;
  v_session public.work_sessions;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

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
