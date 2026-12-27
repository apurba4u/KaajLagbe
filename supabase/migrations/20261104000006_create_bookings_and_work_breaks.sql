-- ==============================================================================
-- Migration: 20261104000006_create_bookings_and_work_breaks.sql
-- Description: Phase 5 part 1 backend: bookings, booking_status_history,
--   work_breaks, exclusion constraint for overlapping confirmed bookings,
--   status-history & immutability triggers, RLS, and server-side booking RPCs.
-- ==============================================================================

create extension if not exists btree_gist;

-- 1. Bookings Table
create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  job_id uuid references public.jobs(id) on delete set null,
  customer_id uuid not null references public.users(id) on delete cascade,
  labour_id uuid not null references public.users(id) on delete cascade,
  skill_id uuid references public.skills(id) on delete restrict,
  work_date date not null,
  start_time time not null,
  end_time time not null,
  wage numeric not null check (wage >= 0),
  agreed_terms text,
  customer_agreed boolean not null default true,
  labour_agreed boolean not null default false,
  status text not null default 'pending' check (
    status in ('pending', 'accepted', 'confirmed', 'in_progress', 'completed', 'cancelled', 'disputed')
  ),
  booking_range tsrange generated always as (
    tsrange(work_date + start_time, work_date + end_time, '[)')
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (start_time < end_time),
  check (customer_id <> labour_id)
);

create index if not exists idx_bookings_customer on public.bookings(customer_id);
create index if not exists idx_bookings_labour on public.bookings(labour_id);
create index if not exists idx_bookings_status on public.bookings(status);

-- Prevent overlapping confirmed or in_progress bookings for the same labour
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'bookings_no_confirmed_overlap'
  ) then
    alter table public.bookings
      add constraint bookings_no_confirmed_overlap
      exclude using gist (
        labour_id with =,
        booking_range with &&
      )
      where (status in ('confirmed', 'in_progress'));
  end if;
end $$;

drop trigger if exists set_bookings_updated_at on public.bookings;
create trigger set_bookings_updated_at
  before update on public.bookings
  for each row execute function public.handle_updated_at();

alter table public.bookings enable row level security;

drop policy if exists "Customers and labours can view own bookings" on public.bookings;
create policy "Customers and labours can view own bookings"
  on public.bookings for select
  using (customer_id = auth.uid() or labour_id = auth.uid());

drop policy if exists "Admins can view all bookings" on public.bookings;
create policy "Admins can view all bookings"
  on public.bookings for select
  using (public.is_admin());

-- 2. Booking Status History Table
create table if not exists public.booking_status_history (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  old_status text,
  new_status text not null,
  changed_by uuid references public.users(id) on delete set null,
  reason text,
  created_at timestamptz not null default now()
);

create index if not exists idx_booking_status_history_booking on public.booking_status_history(booking_id, created_at);

alter table public.booking_status_history enable row level security;

drop policy if exists "Booking participants can view status history" on public.booking_status_history;
create policy "Booking participants can view status history"
  on public.booking_status_history for select
  using (
    exists (
      select 1 from public.bookings b
      where b.id = booking_id
        and (b.customer_id = auth.uid() or b.labour_id = auth.uid())
    )
  );

drop policy if exists "Admins can view all booking status history" on public.booking_status_history;
create policy "Admins can view all booking status history"
  on public.booking_status_history for select
  using (public.is_admin());

-- 3. Work Breaks Table
create table if not exists public.work_breaks (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  start_time time not null,
  end_time time not null,
  break_type text not null default 'rest',
  created_at timestamptz not null default now(),
  check (start_time < end_time)
);

create index if not exists idx_work_breaks_booking on public.work_breaks(booking_id);

alter table public.work_breaks enable row level security;

drop policy if exists "Booking participants can view work breaks" on public.work_breaks;
create policy "Booking participants can view work breaks"
  on public.work_breaks for select
  using (
    exists (
      select 1 from public.bookings b
      where b.id = booking_id
        and (b.customer_id = auth.uid() or b.labour_id = auth.uid())
    )
  );

drop policy if exists "Admins can view all work breaks" on public.work_breaks;
create policy "Admins can view all work breaks"
  on public.work_breaks for select
  using (public.is_admin());

-- 4. Immutability & Status Logging Triggers
create or replace function public.enforce_booking_status_immutability()
returns trigger
language plpgsql
as $$
begin
  if auth.uid() is not null and current_setting('app.booking_rpc', true) is distinct from 'true' then
    if (new.status is distinct from old.status)
      or (new.customer_agreed is distinct from old.customer_agreed)
      or (new.labour_agreed is distinct from old.labour_agreed) then
      raise exception 'Unauthorized: Booking status can only be changed via server-side RPCs.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists check_booking_status_immutability on public.bookings;
create trigger check_booking_status_immutability
  before update on public.bookings
  for each row execute function public.enforce_booking_status_immutability();

create or replace function public.log_booking_status_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.booking_status_history (booking_id, old_status, new_status, changed_by)
    values (new.id, null, new.status, coalesce(auth.uid(), new.customer_id));
  elsif tg_op = 'UPDATE' and new.status is distinct from old.status then
    insert into public.booking_status_history (booking_id, old_status, new_status, changed_by)
    values (new.id, old.status, new.status, auth.uid());
  end if;
  return new;
end;
$$;

drop trigger if exists trg_log_booking_status_change on public.bookings;
create trigger trg_log_booking_status_change
  after insert or update of status on public.bookings
  for each row execute function public.log_booking_status_change();

-- 5. Server-Side Booking RPCs
create or replace function public.create_booking(
  p_labour_id uuid,
  p_work_date date,
  p_start_time time,
  p_end_time time,
  p_wage numeric,
  p_skill_id uuid default null,
  p_job_id uuid default null,
  p_agreed_terms text default null,
  p_rest_start time default null,
  p_rest_end time default null
)
returns public.bookings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer_id uuid := auth.uid();
  v_customer_status text;
  v_labour_status text;
  v_availability text;
  v_window text;
  v_avail_start time;
  v_avail_end time;
  v_requested_range tsrange;
  v_booking public.bookings;
begin
  if v_customer_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select account_status into v_customer_status
  from public.users
  where id = v_customer_id and role = 'customer';

  if v_customer_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved customers can create bookings.';
  end if;

  select account_status into v_labour_status
  from public.users
  where id = p_labour_id and role = 'labour';

  if v_labour_status is distinct from 'approved' then
    raise exception 'Invalid labour: Only approved labours can be booked.';
  end if;

  if p_start_time >= p_end_time then
    raise exception 'Invalid time interval: start_time must be before end_time.';
  end if;

  select availability into v_availability
  from public.labour_profiles
  where user_id = p_labour_id;

  v_window := substring(coalesce(v_availability, '') from '([0-9]{1,2}:[0-9]{2}-[0-9]{1,2}:[0-9]{2})');
  if v_window is null then
    raise exception 'Labour availability schedule is not configured.';
  end if;

  v_avail_start := split_part(v_window, '-', 1)::time;
  v_avail_end := split_part(v_window, '-', 2)::time;

  if p_start_time < v_avail_start or p_end_time > v_avail_end then
    raise exception 'Work-hour mismatch: Requested interval (% - %) falls outside labour availability (% - %).',
      p_start_time, p_end_time, v_avail_start, v_avail_end;
  end if;

  if p_rest_start is not null or p_rest_end is not null then
    if p_rest_start is null or p_rest_end is null
       or p_rest_start >= p_rest_end
       or p_rest_start < p_start_time
       or p_rest_end > p_end_time then
      raise exception 'Invalid rest interval: Rest break must lie strictly within booking hours.';
    end if;
  end if;

  v_requested_range := tsrange(p_work_date + p_start_time, p_work_date + p_end_time, '[)');
  if exists (
    select 1 from public.bookings b
    where b.labour_id = p_labour_id
      and b.status in ('confirmed', 'in_progress')
      and b.booking_range && v_requested_range
  ) then
    raise exception 'Schedule conflict: Labour already has a confirmed booking during this time.';
  end if;

  perform set_config('app.booking_rpc', 'true', true);

  insert into public.bookings (
    job_id,
    customer_id,
    labour_id,
    skill_id,
    work_date,
    start_time,
    end_time,
    wage,
    agreed_terms,
    customer_agreed,
    labour_agreed,
    status
  )
  values (
    p_job_id,
    v_customer_id,
    p_labour_id,
    p_skill_id,
    p_work_date,
    p_start_time,
    p_end_time,
    p_wage,
    p_agreed_terms,
    true,
    false,
    'pending'
  )
  returning * into v_booking;

  if p_rest_start is not null then
    insert into public.work_breaks (booking_id, start_time, end_time, break_type)
    values (v_booking.id, p_rest_start, p_rest_end, 'rest');
  end if;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    p_labour_id,
    'New Booking Request',
    'You have received a new booking request for ' || p_work_date::text || ' (' || p_start_time::text || ' - ' || p_end_time::text || ').',
    'booking_request',
    jsonb_build_object('booking_id', v_booking.id, 'customer_id', v_customer_id)
  );

  return v_booking;
end;
$$;

create or replace function public.accept_booking(p_booking_id uuid)
returns public.bookings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_user_status text;
  v_booking public.bookings;
  v_next_status text;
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

  if v_booking.labour_id <> v_user_id then
    raise exception 'Unauthorized: Only the assigned labour can accept this booking.';
  end if;

  select account_status into v_user_status
  from public.users
  where id = v_user_id and role = 'labour';

  if v_user_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved labours can accept bookings.';
  end if;

  if v_booking.status <> 'pending' then
    raise exception 'Invalid status transition: Only pending bookings can be accepted.';
  end if;

  if exists (
    select 1 from public.bookings b
    where b.labour_id = v_user_id
      and b.id <> p_booking_id
      and b.status in ('confirmed', 'in_progress')
      and b.booking_range && v_booking.booking_range
  ) then
    raise exception 'Schedule conflict: Another confirmed booking overlaps this time slot.';
  end if;

  -- Confirmed only when both parties have agreed
  v_next_status := case when v_booking.customer_agreed then 'confirmed' else 'accepted' end;

  perform set_config('app.booking_rpc', 'true', true);

  update public.bookings
  set labour_agreed = true,
      status = v_next_status
  where id = p_booking_id
  returning * into v_booking;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_booking.customer_id,
    'Booking Confirmed',
    'Your booking for ' || v_booking.work_date::text || ' has been accepted and confirmed.',
    'booking_accepted',
    jsonb_build_object('booking_id', v_booking.id, 'labour_id', v_user_id)
  );

  return v_booking;
end;
$$;

create or replace function public.reject_booking(
  p_booking_id uuid,
  p_reason text default null
)
returns public.bookings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_user_status text;
  v_booking public.bookings;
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

  if v_booking.labour_id <> v_user_id then
    raise exception 'Unauthorized: Only the assigned labour can reject this booking.';
  end if;

  select account_status into v_user_status
  from public.users
  where id = v_user_id and role = 'labour';

  if v_user_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved labours can reject bookings.';
  end if;

  if v_booking.status not in ('pending', 'accepted') then
    raise exception 'Invalid status transition: Cannot reject booking in % status.', v_booking.status;
  end if;

  perform set_config('app.booking_rpc', 'true', true);

  update public.bookings
  set status = 'cancelled'
  where id = p_booking_id
  returning * into v_booking;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_booking.customer_id,
    'Booking Declined',
    coalesce(nullif(trim(p_reason), ''), 'The labour declined your booking request.'),
    'booking_rejected',
    jsonb_build_object('booking_id', v_booking.id, 'labour_id', v_user_id)
  );

  return v_booking;
end;
$$;

create or replace function public.cancel_booking(
  p_booking_id uuid,
  p_reason text default null
)
returns public.bookings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_booking public.bookings;
  v_notify_user uuid;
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

  if v_booking.customer_id <> v_user_id and v_booking.labour_id <> v_user_id then
    raise exception 'Unauthorized: Only booking participants can cancel.';
  end if;

  if v_booking.status not in ('pending', 'accepted', 'confirmed') then
    raise exception 'Invalid status transition: Cannot cancel booking in % status.', v_booking.status;
  end if;

  perform set_config('app.booking_rpc', 'true', true);

  update public.bookings
  set status = 'cancelled'
  where id = p_booking_id
  returning * into v_booking;

  v_notify_user := case
    when v_user_id = v_booking.customer_id then v_booking.labour_id
    else v_booking.customer_id
  end;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_notify_user,
    'Booking Cancelled',
    coalesce(nullif(trim(p_reason), ''), 'A booking has been cancelled.'),
    'booking_cancelled',
    jsonb_build_object('booking_id', v_booking.id, 'cancelled_by', v_user_id)
  );

  return v_booking;
end;
$$;
