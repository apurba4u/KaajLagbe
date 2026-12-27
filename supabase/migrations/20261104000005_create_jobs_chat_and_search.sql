-- ==============================================================================
-- Migration: 20261104000005_create_jobs_chat_and_search.sql
-- Description: Phase 4 backend: jobs table, chat_messages table with Realtime,
--   and search_labours RPC returning approved labours with per-skill scores/badges.
-- ==============================================================================

-- 1. Jobs Table
create table if not exists public.jobs (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.users(id) on delete cascade,
  title text not null,
  description text,
  skill_id uuid not null references public.skills(id) on delete restrict,
  location text not null,
  work_date date not null,
  start_time text not null,
  end_time text not null,
  budget numeric not null check (budget >= 0),
  instructions text,
  status text not null default 'open' check (status in ('open', 'booked', 'cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_jobs_customer on public.jobs(customer_id);
create index if not exists idx_jobs_status on public.jobs(status);
create index if not exists idx_jobs_skill on public.jobs(skill_id);

alter table public.jobs enable row level security;

drop policy if exists "Customers can view own jobs" on public.jobs;
create policy "Customers can view own jobs"
  on public.jobs for select
  using (customer_id = auth.uid());

drop policy if exists "Approved labours can view open jobs" on public.jobs;
create policy "Approved labours can view open jobs"
  on public.jobs for select
  using (
    status = 'open'
    and exists (
      select 1 from public.users u
      where u.id = auth.uid()
        and u.role = 'labour'
        and u.account_status = 'approved'
    )
  );

drop policy if exists "Admins can view all jobs" on public.jobs;
create policy "Admins can view all jobs"
  on public.jobs for select
  using (public.is_admin());

drop policy if exists "Approved customers can insert jobs" on public.jobs;
create policy "Approved customers can insert jobs"
  on public.jobs for insert
  with check (
    customer_id = auth.uid()
    and exists (
      select 1 from public.users u
      where u.id = auth.uid()
        and u.role = 'customer'
        and u.account_status = 'approved'
    )
  );

drop policy if exists "Customers can update own jobs" on public.jobs;
create policy "Customers can update own jobs"
  on public.jobs for update
  using (customer_id = auth.uid())
  with check (customer_id = auth.uid());

drop policy if exists "Customers can delete own jobs" on public.jobs;
create policy "Customers can delete own jobs"
  on public.jobs for delete
  using (customer_id = auth.uid());

-- 2. Chat Messages Table (job-linked, Realtime enabled)
create table if not exists public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  sender_id uuid not null references public.users(id) on delete cascade,
  receiver_id uuid not null references public.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) > 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_chat_messages_job on public.chat_messages(job_id, created_at);
create index if not exists idx_chat_messages_sender on public.chat_messages(sender_id);
create index if not exists idx_chat_messages_receiver on public.chat_messages(receiver_id);

alter table public.chat_messages enable row level security;

drop policy if exists "Sender or receiver can read chat messages" on public.chat_messages;
create policy "Sender or receiver can read chat messages"
  on public.chat_messages for select
  using (sender_id = auth.uid() or receiver_id = auth.uid());

drop policy if exists "Approved users can send chat messages" on public.chat_messages;
create policy "Approved users can send chat messages"
  on public.chat_messages for insert
  with check (
    sender_id = auth.uid()
    and receiver_id <> auth.uid()
    and exists (
      select 1 from public.users u
      where u.id = auth.uid()
        and u.account_status = 'approved'
    )
  );

-- Enable Supabase Realtime idempotently for chat_messages
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'chat_messages'
    ) then
      alter publication supabase_realtime add table public.chat_messages;
    end if;
  end if;
end $$;

-- 3. Search RPC: search_labours
-- Returns ONLY approved labours with per-skill read-only score & badge_active.
create or replace function public.search_labours(
  p_skill text default null,
  p_area text default null,
  p_max_wage numeric default null,
  p_min_score numeric default null,
  p_only_verified boolean default false
)
returns table (
  labour_id uuid,
  full_name text,
  avatar_url text,
  service_area text,
  expected_wage numeric,
  availability text,
  experience text,
  skills jsonb
)
language sql
security definer
set search_path = public
as $$
  select
    u.id as labour_id,
    u.full_name,
    u.avatar_url,
    lp.service_area,
    lp.expected_wage,
    lp.availability,
    lp.experience,
    coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'skill_id', s.id,
            'skill_name', s.name,
            'skill_name_bn', s.name_bn,
            'score', ls.score,
            'badge_active', ls.badge_active
          )
          order by ls.badge_active desc, ls.score desc
        )
        from public.labour_skills ls
        join public.skills s on s.id = ls.skill_id
        where ls.labour_id = u.id
      ),
      '[]'::jsonb
    ) as skills
  from public.users u
  join public.labour_profiles lp on lp.user_id = u.id
  where u.role = 'labour'
    and u.account_status = 'approved'
    and (
      p_area is null
      or trim(p_area) = ''
      or lp.service_area ilike '%' || trim(p_area) || '%'
    )
    and (
      p_max_wage is null
      or lp.expected_wage <= p_max_wage
    )
    and (
      (p_skill is null or trim(p_skill) = '')
      and coalesce(p_only_verified, false) = false
      and p_min_score is null
      or exists (
        select 1
        from public.labour_skills ls2
        join public.skills s2 on s2.id = ls2.skill_id
        where ls2.labour_id = u.id
          and (
            p_skill is null
            or trim(p_skill) = ''
            or s2.name ilike '%' || trim(p_skill) || '%'
            or s2.name_bn ilike '%' || trim(p_skill) || '%'
          )
          and (not coalesce(p_only_verified, false) or ls2.badge_active = true)
          and (p_min_score is null or ls2.score >= p_min_score)
      )
    )
  order by lp.expected_wage asc nulls last, u.full_name asc;
$$;
