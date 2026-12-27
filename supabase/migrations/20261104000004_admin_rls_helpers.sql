-- ==============================================================================
-- Migration: 20261104000004_admin_rls_helpers.sql
-- Description: Adds security definer public.is_admin() helper to prevent
--   self-referencing RLS recursion on public.users and ensures admins can
--   read all users, identity_verifications, and identity-documents storage.
-- ==============================================================================

create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'
  );
$$;

-- Fix self-referencing policy on public.users to use public.is_admin()
drop policy if exists "Users can view own profile or admins can view all" on public.users;
create policy "Users can view own profile or admins can view all"
  on public.users
  for select
  using (
    auth.uid() = id
    or public.is_admin()
  );

-- Ensure admins can view all identity verifications cleanly
drop policy if exists "Admins can view all identity verifications" on public.identity_verifications;
create policy "Admins can view all identity verifications"
  on public.identity_verifications for select
  using (public.is_admin());

-- Ensure admins can view all identity-documents storage objects cleanly
drop policy if exists "Users can view own identity documents" on storage.objects;
create policy "Users can view own identity documents"
  on storage.objects for select
  using (
    bucket_id = 'identity-documents'
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or public.is_admin()
    )
  );
