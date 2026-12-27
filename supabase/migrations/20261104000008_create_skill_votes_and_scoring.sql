-- ==============================================================================
-- Migration: 20261104000008_create_skill_votes_and_scoring.sql
-- Description: Phase 6 backend: skill_votes, server-side score & badge
--   recalculation (max(0, pos - 0.5*neg), badge >= 200), audit_logs &
--   notifications, cast_skill_vote RPC, and admin_void_skill_vote RPC.
-- Note on Demo Seed: Demo accounts (e.g., Karim's Electrician score 245.5) are
--   pre-seeded in 003 for UI demonstration. Any live vote via cast_skill_vote
--   or admin_void_skill_vote recalculates labour_skills.score strictly from
--   non-voided rows in public.skill_votes.
-- ==============================================================================

alter table public.labour_skills
  add column if not exists baseline_score numeric not null default 0;

-- Preserve Karim Mia's historical demo baseline scores (245.5 / 212.0 / 146.5) across recalculations
update public.labour_skills ls
set baseline_score = ls.score
from public.users u
where ls.labour_id = u.id
  and u.id = '00000000-0000-0000-0000-000000000003'::uuid
  and ls.baseline_score = 0
  and ls.score > 0;

-- 1. Skill Votes Table
create table if not exists public.skill_votes (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.users(id) on delete cascade,
  labour_id uuid not null references public.users(id) on delete cascade,
  skill_id uuid not null references public.skills(id) on delete cascade,
  vote text not null check (vote in ('positive', 'negative')),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  voided boolean not null default false,
  void_reason text,
  created_at timestamptz not null default now(),
  unique (customer_id, labour_id, skill_id)
);

create index if not exists idx_skill_votes_labour_skill on public.skill_votes(labour_id, skill_id);
create index if not exists idx_skill_votes_booking on public.skill_votes(booking_id);

alter table public.skill_votes enable row level security;

drop policy if exists "Participants can view relevant skill votes" on public.skill_votes;
create policy "Participants can view relevant skill votes"
  on public.skill_votes for select
  using (customer_id = auth.uid() or labour_id = auth.uid());

drop policy if exists "Admins can view all skill votes" on public.skill_votes;
create policy "Admins can view all skill votes"
  on public.skill_votes for select
  using (public.is_admin());

-- 2. Update labour_skills immutability trigger to allow server-side voting RPCs
create or replace function public.enforce_labour_skills_immutability()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Allow service role, admin, or server-side skill vote RPCs
  if auth.uid() is null then
    return new;
  end if;

  if current_setting('app.skill_vote_rpc', true) = 'true' then
    return new;
  end if;

  if exists (select 1 from public.users where id = auth.uid() and role = 'admin') then
    return new;
  end if;

  -- Normal workers and customers cannot alter score or badge_active
  if new.score is distinct from old.score or new.badge_active is distinct from old.badge_active then
    raise exception 'Unauthorized: Skill score and badge status are calculated strictly server-side.';
  end if;

  return new;
end;
$$;

-- 3. Server-Side Score & Badge Recalculation Helper
create or replace function public.recalculate_labour_skill_score(
  p_labour_id uuid,
  p_skill_id uuid,
  p_actor_id uuid default null,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pos bigint := 0;
  v_neg bigint := 0;
  v_new_score numeric;
  v_new_badge boolean;
  v_old_score numeric := 0;
  v_old_badge boolean := false;
  v_baseline_score numeric := 0;
  v_exists boolean := false;
begin
  select
    count(*) filter (where vote = 'positive'),
    count(*) filter (where vote = 'negative')
  into v_pos, v_neg
  from public.skill_votes
  where labour_id = p_labour_id
    and skill_id = p_skill_id
    and voided = false;

  select true, score, badge_active, coalesce(baseline_score, 0)
  into v_exists, v_old_score, v_old_badge, v_baseline_score
  from public.labour_skills
  where labour_id = p_labour_id and skill_id = p_skill_id;

  v_new_score := greatest(0::numeric, coalesce(v_baseline_score, 0) + v_pos::numeric - (0.5 * v_neg::numeric));
  v_new_badge := (v_new_score >= 200);

  perform set_config('app.skill_vote_rpc', 'true', true);

  if coalesce(v_exists, false) then
    update public.labour_skills
    set score = v_new_score,
        badge_active = v_new_badge
    where labour_id = p_labour_id and skill_id = p_skill_id;
  else
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (p_labour_id, p_skill_id, v_new_score, v_new_badge);
  end if;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    p_actor_id,
    'skill_score_recalculated',
    'labour_skill',
    p_labour_id::text || ':' || p_skill_id::text,
    jsonb_build_object(
      'old_score', coalesce(v_old_score, 0),
      'new_score', v_new_score,
      'old_badge', coalesce(v_old_badge, false),
      'new_badge', v_new_badge,
      'positive_votes', v_pos,
      'negative_votes', v_neg,
      'reason', p_reason
    )
  );

  return jsonb_build_object(
    'score', v_new_score,
    'badge_active', v_new_badge,
    'badge_newly_earned', (not coalesce(v_old_badge, false) and v_new_badge)
  );
end;
$$;

-- 4. RPC: cast_skill_vote(p_booking_id, p_skill_id, p_vote)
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

-- 5. Admin RPC: admin_void_skill_vote(p_vote_id, p_reason)
create or replace function public.admin_void_skill_vote(
  p_vote_id uuid,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_vote public.skill_votes;
  v_recalc jsonb;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can void skill votes.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Reason is required to void a skill vote.';
  end if;

  select * into v_vote
  from public.skill_votes
  where id = p_vote_id;

  if v_vote.id is null then
    raise exception 'Skill vote not found.';
  end if;

  update public.skill_votes
  set voided = true,
      void_reason = trim(p_reason)
  where id = p_vote_id;

  v_recalc := public.recalculate_labour_skill_score(
    v_vote.labour_id,
    v_vote.skill_id,
    v_admin_id,
    'admin_void:' || trim(p_reason)
  );

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'admin_void_skill_vote',
    'skill_vote',
    p_vote_id::text,
    jsonb_build_object(
      'labour_id', v_vote.labour_id,
      'skill_id', v_vote.skill_id,
      'reason', trim(p_reason),
      'recalculated', v_recalc
    )
  );

  return v_recalc;
end;
$$;
