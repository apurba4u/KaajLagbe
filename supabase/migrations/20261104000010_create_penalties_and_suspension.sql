-- ==============================================================================
-- Migration: 20261104000010_create_penalties_and_suspension.sql
-- Description: Phase 7 part 2 backend: penalties, temporary suspension with
--   ends_at & auto-lift, permanent ban (requires >= 3 confirmed violations),
--   admin_apply_penalty, admin_lift_penalty, appeal_penalty,
--   admin_review_penalty_appeal, and account_status enforcement on cast_skill_vote.
--   Note: IP address alone is never a ground for penalty or ban.
-- ==============================================================================

-- 1. Penalties Table
create table if not exists public.penalties (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  booking_id uuid references public.bookings(id) on delete set null,
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  evidence_ref text,
  decision text not null check (decision in ('partial', 'confirmed')),
  penalty_type text not null check (
    penalty_type in (
      'temporary_suspension',
      'booking_restriction',
      'payout_hold',
      'score_correction',
      'permanent_ban'
    )
  ),
  reason text not null,
  duration_days int,
  ends_at timestamptz,
  appeal_status text not null default 'none' check (
    appeal_status in ('none', 'pending', 'approved', 'rejected')
  ),
  appeal_reason text,
  appealed_at timestamptz,
  status text not null default 'active' check (status in ('active', 'lifted', 'expired')),
  issued_by uuid references public.users(id) on delete set null,
  lifted_by uuid references public.users(id) on delete set null,
  lift_reason text,
  lifted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_penalties_user on public.penalties(user_id);
create index if not exists idx_penalties_complaint on public.penalties(complaint_id);
create index if not exists idx_penalties_status on public.penalties(status);

drop trigger if exists set_penalties_updated_at on public.penalties;
create trigger set_penalties_updated_at
  before update on public.penalties
  for each row execute function public.handle_updated_at();

alter table public.penalties enable row level security;

drop policy if exists "Users can view own penalties and admins view all" on public.penalties;
create policy "Users can view own penalties and admins view all"
  on public.penalties for select
  using (user_id = auth.uid() or public.is_admin());

-- 2. Auto-Lift Expired Temporary Suspensions
create or replace function public.refresh_my_account_status()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_status text;
  v_has_active_ban_or_susp boolean := false;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select account_status into v_status
  from public.users
  where id = v_user_id;

  if v_status = 'suspended' then
    update public.penalties
    set status = 'expired'
    where user_id = v_user_id
      and penalty_type = 'temporary_suspension'
      and status = 'active'
      and ends_at is not null
      and ends_at <= now();

    select exists (
      select 1 from public.penalties
      where user_id = v_user_id
        and status = 'active'
        and penalty_type in ('temporary_suspension', 'permanent_ban')
    ) into v_has_active_ban_or_susp;

    if not v_has_active_ban_or_susp then
      update public.users
      set account_status = 'approved'
      where id = v_user_id;

      v_status := 'approved';

      insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
      values (
        v_user_id,
        'auto_lift_suspension',
        'user',
        v_user_id::text,
        jsonb_build_object('reason', 'Temporary suspension duration expired')
      );

      insert into public.notifications (user_id, title, body, type, data)
      values (
        v_user_id,
        'Suspension Lifted',
        'Your temporary suspension has ended and your account is active again.',
        'penalty_lifted',
        jsonb_build_object('user_id', v_user_id)
      );
    end if;
  end if;

  return v_status;
end;
$$;

-- 3. RPC: admin_apply_penalty
create or replace function public.admin_apply_penalty(
  p_complaint_id uuid,
  p_user_id uuid,
  p_penalty_type text,
  p_reason text,
  p_duration_days int default 7,
  p_evidence_ref text default null
)
returns public.penalties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_complaint public.complaints;
  v_confirmed_count bigint := 0;
  v_ends_at timestamptz := null;
  v_duration int := null;
  v_penalty public.penalties;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can apply penalties.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Reason is required to apply a penalty.';
  end if;

  if p_penalty_type not in (
    'temporary_suspension',
    'booking_restriction',
    'payout_hold',
    'score_correction',
    'permanent_ban'
  ) then
    raise exception 'Invalid penalty type.';
  end if;

  select * into v_complaint
  from public.complaints
  where id = p_complaint_id;

  if v_complaint.id is null then
    raise exception 'Complaint not found.';
  end if;

  if v_complaint.decision is null or v_complaint.decision not in ('partial', 'confirmed') then
    raise exception 'Invalid complaint decision: Penalties require a partial or confirmed complaint decision.';
  end if;

  if p_user_id <> v_complaint.complainant_id and p_user_id <> v_complaint.against_id then
    raise exception 'Invalid user: User is not a party to this complaint.';
  end if;

  if p_penalty_type = 'permanent_ban' then
    select count(distinct c.id)
    into v_confirmed_count
    from public.complaints c
    where c.decision = 'confirmed'
      and (
        c.against_id = p_user_id
        or exists (
          select 1 from public.penalties p
          where p.complaint_id = c.id and p.user_id = p_user_id
        )
      );

    if v_confirmed_count < 3 then
      raise exception 'Permanent ban requires at least 3 confirmed serious violations for this user.';
    end if;
  end if;

  if p_penalty_type = 'temporary_suspension' then
    v_duration := greatest(1, coalesce(p_duration_days, 7));
    v_ends_at := now() + make_interval(days => v_duration);
  end if;

  insert into public.penalties (
    user_id,
    booking_id,
    complaint_id,
    evidence_ref,
    decision,
    penalty_type,
    reason,
    duration_days,
    ends_at,
    appeal_status,
    status,
    issued_by
  )
  values (
    p_user_id,
    v_complaint.booking_id,
    p_complaint_id,
    nullif(trim(coalesce(p_evidence_ref, '')), ''),
    v_complaint.decision,
    p_penalty_type,
    trim(p_reason),
    v_duration,
    v_ends_at,
    'none',
    'active',
    v_admin_id
  )
  returning * into v_penalty;

  if p_penalty_type = 'temporary_suspension' then
    update public.users
    set account_status = 'suspended'
    where id = p_user_id
      and account_status <> 'permanently_banned';
  elsif p_penalty_type = 'permanent_ban' then
    update public.users
    set account_status = 'permanently_banned'
    where id = p_user_id;
  end if;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'admin_apply_penalty',
    'penalty',
    v_penalty.id::text,
    jsonb_build_object(
      'user_id', p_user_id,
      'complaint_id', p_complaint_id,
      'penalty_type', p_penalty_type,
      'decision', v_complaint.decision,
      'reason', trim(p_reason),
      'ends_at', v_ends_at
    )
  );

  insert into public.notifications (user_id, title, body, type, data)
  values (
    p_user_id,
    'Account Penalty Applied',
    'An administrator issued a ' || replace(p_penalty_type, '_', ' ') || ' penalty: ' || trim(p_reason),
    'penalty_applied',
    jsonb_build_object('penalty_id', v_penalty.id, 'penalty_type', p_penalty_type, 'ends_at', v_ends_at)
  );

  return v_penalty;
end;
$$;

-- 4. RPC: admin_lift_penalty
create or replace function public.admin_lift_penalty(
  p_penalty_id uuid,
  p_reason text
)
returns public.penalties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_penalty public.penalties;
  v_has_other_active boolean := false;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can lift penalties.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Reason is required to lift a penalty.';
  end if;

  select * into v_penalty
  from public.penalties
  where id = p_penalty_id;

  if v_penalty.id is null then
    raise exception 'Penalty not found.';
  end if;

  update public.penalties
  set status = 'lifted',
      lifted_by = v_admin_id,
      lift_reason = trim(p_reason),
      lifted_at = now()
  where id = p_penalty_id
  returning * into v_penalty;

  select exists (
    select 1 from public.penalties
    where user_id = v_penalty.user_id
      and status = 'active'
      and penalty_type in ('temporary_suspension', 'permanent_ban')
  ) into v_has_other_active;

  if not v_has_other_active then
    update public.users
    set account_status = 'approved'
    where id = v_penalty.user_id
      and account_status in ('suspended', 'permanently_banned');
  end if;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'admin_lift_penalty',
    'penalty',
    p_penalty_id::text,
    jsonb_build_object('user_id', v_penalty.user_id, 'reason', trim(p_reason))
  );

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_penalty.user_id,
    'Penalty Lifted',
    'Your penalty has been lifted: ' || trim(p_reason),
    'penalty_lifted',
    jsonb_build_object('penalty_id', p_penalty_id)
  );

  return v_penalty;
end;
$$;

-- 5. RPC: appeal_penalty
create or replace function public.appeal_penalty(
  p_penalty_id uuid,
  p_reason text
)
returns public.penalties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_penalty public.penalties;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Appeal reason is required.';
  end if;

  select * into v_penalty
  from public.penalties
  where id = p_penalty_id;

  if v_penalty.id is null then
    raise exception 'Penalty not found.';
  end if;

  if v_penalty.user_id <> v_user_id then
    raise exception 'Unauthorized: You can only appeal your own penalty.';
  end if;

  if v_penalty.status <> 'active' then
    raise exception 'Only active penalties can be appealed.';
  end if;

  update public.penalties
  set appeal_status = 'pending',
      appeal_reason = trim(p_reason),
      appealed_at = now()
  where id = p_penalty_id
  returning * into v_penalty;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_user_id,
    'appeal_penalty',
    'penalty',
    p_penalty_id::text,
    jsonb_build_object('reason', trim(p_reason))
  );

  return v_penalty;
end;
$$;

-- 6. RPC: admin_review_penalty_appeal
create or replace function public.admin_review_penalty_appeal(
  p_penalty_id uuid,
  p_approve boolean,
  p_note text
)
returns public.penalties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_penalty public.penalties;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can review penalty appeals.';
  end if;

  if p_note is null or trim(p_note) = '' then
    raise exception 'Review note is required.';
  end if;

  if p_approve then
    update public.penalties
    set appeal_status = 'approved'
    where id = p_penalty_id;

    v_penalty := public.admin_lift_penalty(p_penalty_id, p_note);
  else
    update public.penalties
    set appeal_status = 'rejected'
    where id = p_penalty_id
    returning * into v_penalty;

    insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
    values (
      v_admin_id,
      'admin_reject_penalty_appeal',
      'penalty',
      p_penalty_id::text,
      jsonb_build_object('note', trim(p_note))
    );

    insert into public.notifications (user_id, title, body, type, data)
    values (
      v_penalty.user_id,
      'Penalty Appeal Rejected',
      'Your penalty appeal was rejected: ' || trim(p_note),
      'penalty_appeal_rejected',
      jsonb_build_object('penalty_id', p_penalty_id)
    );
  end if;

  return v_penalty;
end;
$$;

-- 7. Block suspended / permanently_banned users from cast_skill_vote as well
create or replace function public.cast_skill_vote(
  p_booking_id uuid,
  p_skill_id uuid,
  p_vote text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer_id uuid := auth.uid();
  v_customer_status text;
  v_booking public.bookings;
  v_session_ok boolean := false;
  v_recalc jsonb;
  v_score numeric;
  v_badge_active boolean;
  v_badge_newly_earned boolean;
begin
  if v_customer_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select account_status into v_customer_status
  from public.users
  where id = v_customer_id;

  if v_customer_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved accounts can cast skill votes.';
  end if;

  if p_vote not in ('positive', 'negative') then
    raise exception 'Invalid vote: Must be positive or negative.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_booking.customer_id <> v_customer_id then
    raise exception 'Unauthorized: Only the booking customer can rate this worker.';
  end if;

  if v_booking.status <> 'completed' then
    raise exception 'Booking not completed: You can only vote after the booking is completed.';
  end if;

  select exists (
    select 1 from public.work_sessions ws
    where ws.booking_id = p_booking_id
      and ws.status = 'completed'
      and ws.checkout_at is not null
  ) into v_session_ok;

  if not v_session_ok then
    raise exception 'Unverified work session: A completed on-site work session is required to vote.';
  end if;

  if v_booking.skill_id is null or v_booking.skill_id <> p_skill_id then
    raise exception 'Skill mismatch: Vote skill must match the booked skill.';
  end if;

  if exists (
    select 1 from public.skill_votes sv
    where sv.customer_id = v_customer_id
      and sv.labour_id = v_booking.labour_id
      and sv.skill_id = p_skill_id
  ) then
    raise exception 'Duplicate vote: You have already rated this worker for this skill.';
  end if;

  insert into public.skill_votes (
    customer_id,
    labour_id,
    skill_id,
    vote,
    booking_id
  )
  values (
    v_customer_id,
    v_booking.labour_id,
    p_skill_id,
    p_vote,
    p_booking_id
  );

  v_recalc := public.recalculate_labour_skill_score(
    v_booking.labour_id,
    p_skill_id,
    v_customer_id,
    'customer_vote:' || p_vote
  );

  v_score := (v_recalc->>'score')::numeric;
  v_badge_active := (v_recalc->>'badge_active')::boolean;
  v_badge_newly_earned := (v_recalc->>'badge_newly_earned')::boolean;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_booking.labour_id,
    'New Skill Vote',
    'You received a ' || p_vote || ' skill vote. Current score: ' || v_score::text,
    'skill_vote',
    jsonb_build_object('booking_id', p_booking_id, 'skill_id', p_skill_id, 'vote', p_vote, 'score', v_score)
  );

  if v_badge_newly_earned then
    insert into public.notifications (user_id, title, body, type, data)
    values (
      v_booking.labour_id,
      'Skill Badge Earned!',
      'Congratulations! Your skill score reached ' || v_score::text || ' and your Verified Badge is now active.',
      'badge_earned',
      jsonb_build_object('skill_id', p_skill_id, 'score', v_score)
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'vote', p_vote,
    'score', v_score,
    'badge_active', v_badge_active
  );
end;
$$;
