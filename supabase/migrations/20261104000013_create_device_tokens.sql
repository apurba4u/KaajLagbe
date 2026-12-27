-- ==============================================================================
-- Migration: 20261104000013_create_device_tokens.sql
-- Description: Task F2: Optional FCM push notification device_tokens table
--   with strict own-row-only RLS.
-- ==============================================================================

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  token text not null,
  platform text not null check (platform in ('android', 'ios', 'web', 'other')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, token)
);

create index if not exists idx_device_tokens_user on public.device_tokens(user_id);

drop trigger if exists set_device_tokens_updated_at on public.device_tokens;
create trigger set_device_tokens_updated_at
  before update on public.device_tokens
  for each row execute function public.handle_updated_at();

alter table public.device_tokens enable row level security;

drop policy if exists "Users can view own device tokens" on public.device_tokens;
create policy "Users can view own device tokens"
  on public.device_tokens for select
  using (user_id = auth.uid());

drop policy if exists "Users can insert own device tokens" on public.device_tokens;
create policy "Users can insert own device tokens"
  on public.device_tokens for insert
  with check (user_id = auth.uid());

drop policy if exists "Users can update own device tokens" on public.device_tokens;
create policy "Users can update own device tokens"
  on public.device_tokens for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "Users can delete own device tokens" on public.device_tokens;
create policy "Users can delete own device tokens"
  on public.device_tokens for delete
  using (user_id = auth.uid());
