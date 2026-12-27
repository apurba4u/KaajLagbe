-- !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
-- DEV/DEMO ONLY - ONE-FILE IDEMPOTENT BOOTSTRAP SCRIPT
-- NEVER RUN THIS SCRIPT ON PRODUCTION!
-- Contains: Migrations 001..005 + Seed demo_users.sql + Verification Queries
-- !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!

-- ==============================================================================
-- Migration: 20261104000001_create_users_table.sql
-- Description: Creates the core public.users table, triggers, and strict RLS policies.
-- ==============================================================================

-- 1. Create public.users table
create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  phone text unique,
  full_name text,
  role text not null default 'customer' check (role in ('customer', 'labour', 'admin')),
  account_status text not null default 'pending_verification' check (
    account_status in (
      'pending_verification',
      'approved',
      'rejected',
      'suspended',
      'permanently_banned'
    )
  ),
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Indexes for rapid lookups
create index if not exists idx_users_phone on public.users(phone);
create index if not exists idx_users_role on public.users(role);
create index if not exists idx_users_account_status on public.users(account_status);

-- 2. Automatic updated_at timestamp trigger
create or replace function public.handle_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

drop trigger if exists set_users_updated_at on public.users;
create trigger set_users_updated_at
  before update on public.users
  for each row
  execute function public.handle_updated_at();

-- 3. Security Guard Trigger: Prevent non-admin users from altering their own role or account_status
create or replace function public.enforce_user_immutability()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  is_admin boolean;
begin
  -- Allow service role, background migrations, or SQL Editor (where auth.uid() is null)
  if auth.uid() is null then
    return new;
  end if;

  -- Check if executing user has admin role
  select exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'
  ) into is_admin;

  -- If not an admin, freeze role and account_status to their old values
  if not coalesce(is_admin, false) then
    if new.role is distinct from old.role then
      raise exception 'Unauthorized: Users cannot change their own role.';
    end if;

    if new.account_status is distinct from old.account_status then
      raise exception 'Unauthorized: Users cannot change their own account verification status.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists protect_user_fields on public.users;
create trigger protect_user_fields
  before update on public.users
  for each row
  execute function public.enforce_user_immutability();

-- 4. Auth Signup Trigger: Auto-populate public.users from auth.users
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  chosen_role text;
  meta_role text;
  user_phone text;
  user_name text;
begin
  -- Extract metadata safely
  meta_role := lower(coalesce(new.raw_user_meta_data->>'role', 'customer'));
  user_phone := coalesce(new.phone, new.raw_user_meta_data->>'phone');
  user_name := new.raw_user_meta_data->>'full_name';

  -- Enforce role rule: Only 'customer' or 'labour' is selectable at signup.
  -- 'admin' is NEVER self-selectable.
  if meta_role = 'labour' then
    chosen_role := 'labour';
  else
    chosen_role := 'customer';
  end if;

  insert into public.users (
    id,
    phone,
    full_name,
    role,
    account_status,
    created_at,
    updated_at
  )
  values (
    new.id,
    user_phone,
    user_name,
    chosen_role,
    'pending_verification',
    now(),
    now()
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_auth_user();

-- 5. Enable Row Level Security (RLS)
alter table public.users enable row level security;

-- Policy: Users can view their own profile; Admins can view all profiles
drop policy if exists "Users can view own profile or admins can view all" on public.users;
create policy "Users can view own profile or admins can view all"
  on public.users
  for select
  using (
    auth.uid() = id
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

-- Policy: Users can update their own profile (name, avatar, etc.)
drop policy if exists "Users can update own profile" on public.users;
create policy "Users can update own profile"
  on public.users
  for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Note: No client-side INSERT policy exists.
-- User creation is handled exclusively via the security definer on_auth_user_created trigger.

-- ==============================================================================
-- Migration: 20261104000002_create_avatars_storage_bucket.sql
-- Description: Creates the public avatars storage bucket and RLS policies.
-- ==============================================================================

-- 1. Create the 'avatars' storage bucket if it does not already exist
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  true,
  2097152, -- 2MB maximum file size
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 2097152,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'image/gif'];

-- 2. Storage Objects RLS Policies
-- Enable RLS on storage.objects (if not already enabled)
alter table storage.objects enable row level security;

-- Policy 1: Anyone can read avatar images (public bucket)
drop policy if exists "Avatars are publicly readable" on storage.objects;
create policy "Avatars are publicly readable"
  on storage.objects
  for select
  using (bucket_id = 'avatars');

-- Policy 2: Authenticated users can upload their own avatar file to their folder
drop policy if exists "Users can upload their own avatar" on storage.objects;
create policy "Users can upload their own avatar"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Policy 3: Authenticated users can update their own avatar
drop policy if exists "Users can update their own avatar" on storage.objects;
create policy "Users can update their own avatar"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Policy 4: Authenticated users can delete their own avatar
drop policy if exists "Users can delete their own avatar" on storage.objects;
create policy "Users can delete their own avatar"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ==============================================================================
-- Migration: 20261104000003_create_identity_and_labour_tables.sql
-- Description: Phase 3 Identity Verification, Skills, Labour Profiles, Audit Logs,
--              Notifications, Private Storage Bucket & Admin Review RPC.
-- ==============================================================================

-- 1. Skills Directory (Seeded with core marketplace skills)
create table if not exists public.skills (
  id uuid primary key default gen_random_uuid(),
  name text unique not null,
  name_bn text not null,
  description text,
  icon_name text,
  created_at timestamptz not null default now()
);

-- Seed core skills idempotently
insert into public.skills (name, name_bn, description, icon_name)
values
  ('Electrician', 'ইলেকট্রিশিয়ান', 'বৈদ্যুতিক ওয়্যারিং, ফ্যান, লাইট ও সার্কিট মেরামত', 'electrical_services'),
  ('Plumber', 'প্লাম্বার', 'পাইপলাইন, পানির কল, বেসিন ও বাথরুম স্যানিটারি কাজ', 'plumbing'),
  ('Cleaner', 'ক্লিনার', 'বাড়ি, অফিস বা বাণিজ্যিক স্থান গভীর পরিষ্কার সেবা', 'cleaning_services'),
  ('Painter', 'পেইন্টার', 'ভবনের ভেতর ও বাহিরের রঙ ও টেক্সচার পেইন্টিং', 'format_paint'),
  ('Gardener', 'মালী', 'বাগান পরিচর্যা, ঘাস কাটা ও গাছ রোপণ সেবা', 'yard'),
  ('Carpenter', 'কাঠমিস্ত্রি', 'কাঠের আসবাবপত্র তৈরি, মেরামত ও পলিশিং', 'carpenter'),
  ('Moving Helper', 'মুভিং হেল্পার', 'আসবাবপত্র ও মালামাল সাবধানে লোডিং, আনলোডিং ও শিফটিং', 'local_shipping')
on conflict (name) do nothing;

create index if not exists idx_skills_name on public.skills(name);

-- Enable RLS for skills
alter table public.skills enable row level security;

drop policy if exists "Anyone can read skills directory" on public.skills;
create policy "Anyone can read skills directory"
  on public.skills for select
  using (true);

drop policy if exists "Only admin can insert or modify skills" on public.skills;
create policy "Only admin can insert or modify skills"
  on public.skills for all
  using (
    exists (
      select 1 from public.users
      where id = auth.uid() and role = 'admin'
    )
  );

-- 2. Identity Verifications Table
create table if not exists public.identity_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  document_type text not null check (document_type in ('nid', 'passport')),
  document_number text not null,
  front_path text not null,
  back_path text,
  selfie_path text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  admin_id uuid references public.users(id) on delete set null,
  rejection_reason text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists idx_id_verifications_user on public.identity_verifications(user_id);
create index if not exists idx_id_verifications_status on public.identity_verifications(status);

-- Enable RLS for identity_verifications
alter table public.identity_verifications enable row level security;

drop policy if exists "Users can view their own identity verifications" on public.identity_verifications;
create policy "Users can view their own identity verifications"
  on public.identity_verifications for select
  using (user_id = auth.uid());

drop policy if exists "Admins can view all identity verifications" on public.identity_verifications;
create policy "Admins can view all identity verifications"
  on public.identity_verifications for select
  using (
    exists (
      select 1 from public.users
      where id = auth.uid() and role = 'admin'
    )
  );

drop policy if exists "Users can submit their own identity verification" on public.identity_verifications;
create policy "Users can submit their own identity verification"
  on public.identity_verifications for insert
  with check (
    user_id = auth.uid()
    and status = 'pending'
    and admin_id is null
    and reviewed_at is null
  );

-- Direct client updates/deletes on verification records are disabled (admin reviews via RPC)
drop policy if exists "Only admin can update identity verifications" on public.identity_verifications;
create policy "Only admin can update identity verifications"
  on public.identity_verifications for update
  using (
    exists (
      select 1 from public.users
      where id = auth.uid() and role = 'admin'
    )
  );

-- 3. Labour Profiles Table
create table if not exists public.labour_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique not null references public.users(id) on delete cascade,
  experience text,
  service_area text,
  expected_wage numeric,
  availability text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_labour_profiles_user on public.labour_profiles(user_id);

-- Updated_at trigger for labour_profiles
drop trigger if exists set_labour_profiles_updated_at on public.labour_profiles;
create trigger set_labour_profiles_updated_at
  before update on public.labour_profiles
  for each row
  execute function public.handle_updated_at();

-- Enable RLS for labour_profiles
alter table public.labour_profiles enable row level security;

drop policy if exists "Anyone can read labour profiles" on public.labour_profiles;
create policy "Anyone can read labour profiles"
  on public.labour_profiles for select
  using (true);

drop policy if exists "Labours can insert their own profile" on public.labour_profiles;
create policy "Labours can insert their own profile"
  on public.labour_profiles for insert
  with check (user_id = auth.uid());

drop policy if exists "Labours can update their own profile" on public.labour_profiles;
create policy "Labours can update their own profile"
  on public.labour_profiles for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- 4. Labour Skills Table (with server-side score and badge protection)
create table if not exists public.labour_skills (
  id uuid primary key default gen_random_uuid(),
  labour_id uuid not null references public.users(id) on delete cascade,
  skill_id uuid not null references public.skills(id) on delete cascade,
  score numeric not null default 0 check (score >= 0),
  badge_active boolean not null default false,
  created_at timestamptz not null default now(),
  unique (labour_id, skill_id)
);

create index if not exists idx_labour_skills_labour on public.labour_skills(labour_id);
create index if not exists idx_labour_skills_skill on public.labour_skills(skill_id);

-- Trigger: Protect labour_skills score and badge_active from client-side tampering
create or replace function public.enforce_labour_skills_immutability()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Allow service role or admin
  if auth.uid() is null then
    return new;
  end if;

  if exists (select 1 from public.users where id = auth.uid() and role = 'admin') then
    return new;
  end if;

  -- Normal workers cannot alter score or badge_active
  if new.score is distinct from old.score or new.badge_active is distinct from old.badge_active then
    raise exception 'Unauthorized: Skill score and badge status are calculated strictly server-side.';
  end if;

  return new;
end;
$$;

drop trigger if exists protect_labour_skills_fields on public.labour_skills;
create trigger protect_labour_skills_fields
  before update on public.labour_skills
  for each row
  execute function public.enforce_labour_skills_immutability();

-- Enable RLS for labour_skills
alter table public.labour_skills enable row level security;

drop policy if exists "Anyone can view labour skills" on public.labour_skills;
create policy "Anyone can view labour skills"
  on public.labour_skills for select
  using (true);

drop policy if exists "Labours can add skills to their profile" on public.labour_skills;
create policy "Labours can add skills to their profile"
  on public.labour_skills for insert
  with check (
    labour_id = auth.uid()
    and score = 0
    and badge_active = false
  );

drop policy if exists "Labours can remove skills from their profile" on public.labour_skills;
create policy "Labours can remove skills from their profile"
  on public.labour_skills for delete
  using (labour_id = auth.uid());

-- 5. Audit Logs Table
create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.users(id) on delete set null,
  action text not null,
  target_type text not null,
  target_id text not null,
  metadata jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_audit_logs_actor on public.audit_logs(actor_id);
create index if not exists idx_audit_logs_target on public.audit_logs(target_type, target_id);

alter table public.audit_logs enable row level security;

drop policy if exists "Admins can view audit logs" on public.audit_logs;
create policy "Admins can view audit logs"
  on public.audit_logs for select
  using (
    exists (
      select 1 from public.users
      where id = auth.uid() and role = 'admin'
    )
  );

-- 6. Notifications Table
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  title text not null,
  body text not null,
  type text not null default 'general',
  is_read boolean not null default false,
  data jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user on public.notifications(user_id);
create index if not exists idx_notifications_unread on public.notifications(user_id, is_read);

alter table public.notifications enable row level security;

drop policy if exists "Users can view their own notifications" on public.notifications;
create policy "Users can view their own notifications"
  on public.notifications for select
  using (user_id = auth.uid());

drop policy if exists "Users can update read status of their notifications" on public.notifications;
create policy "Users can update read status of their notifications"
  on public.notifications for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- 7. Private Storage Bucket: identity-documents
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'identity-documents',
  'identity-documents',
  false,
  10485760, -- 10MB limit
  array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
on conflict (id) do update set
  public = false,
  file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];

-- RLS for private storage bucket identity-documents
drop policy if exists "Users can upload own identity documents" on storage.objects;
create policy "Users can upload own identity documents"
  on storage.objects for insert
  with check (
    bucket_id = 'identity-documents'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users can view own identity documents" on storage.objects;
create policy "Users can view own identity documents"
  on storage.objects for select
  using (
    bucket_id = 'identity-documents'
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or exists (
        select 1 from public.users
        where id = auth.uid() and role = 'admin'
      )
    )
  );

-- 8. Admin Security Definer RPC: review_identity_verification
create or replace function public.review_identity_verification(
  p_verification_id uuid,
  p_status text,
  p_rejection_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_is_admin boolean;
  v_verification record;
  v_new_account_status text;
  v_notif_title text;
  v_notif_body text;
begin
  -- 1. Security Check: Caller must be authenticated admin
  if v_admin_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select exists (
    select 1 from public.users
    where id = v_admin_id and role = 'admin'
  ) into v_is_admin;

  if not coalesce(v_is_admin, false) then
    raise exception 'Unauthorized: Only administrators can review identity verifications.';
  end if;

  -- 2. Validate target status
  if p_status not in ('approved', 'rejected') then
    raise exception 'Invalid status: Must be approved or rejected.';
  end if;

  -- 3. Fetch verification record
  select * into v_verification
  from public.identity_verifications
  where id = p_verification_id
  for update;

  if not found then
    raise exception 'Identity verification request not found.';
  end if;

  if v_verification.status <> 'pending' then
    raise exception 'Verification request has already been reviewed.';
  end if;

  -- 4. Determine new account status
  if p_status = 'approved' then
    v_new_account_status := 'approved';
    v_notif_title := 'পরিচয় যাচাইকরণ সফল হয়েছে / Identity Verified';
    v_notif_body := 'আপনার জাতীয় পরিচয়পত্র সফলভাবে অনুমোদিত হয়েছে। এখন আপনি কাজ শুরু করতে পারবেন।';
  else
    v_new_account_status := 'rejected';
    v_notif_title := 'পরিচয় যাচাইকরণ বাতিল / Verification Rejected';
    v_notif_body := coalesce(
      p_rejection_reason,
      'আপনার পরিচয়পত্রের তথ্য সঠিক নয়। অনুগ্রহ করে পুনরায় সঠিক নথি আপলোড করুন।'
    );
  end if;

  -- 5. Update identity_verifications
  update public.identity_verifications
  set
    status = p_status,
    admin_id = v_admin_id,
    rejection_reason = p_rejection_reason,
    reviewed_at = now()
  where id = p_verification_id;

  -- 6. Update user's account_status in public.users
  update public.users
  set account_status = v_new_account_status
  where id = v_verification.user_id;

  -- 7. Write to audit_logs
  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'review_identity_verification',
    'identity_verification',
    p_verification_id::text,
    jsonb_build_object(
      'status', p_status,
      'target_user_id', v_verification.user_id,
      'rejection_reason', p_rejection_reason
    )
  );

  -- 8. Insert in-app notification
  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_verification.user_id,
    v_notif_title,
    v_notif_body,
    'identity_verification_' || p_status,
    jsonb_build_object(
      'verification_id', p_verification_id,
      'status', p_status,
      'rejection_reason', p_rejection_reason
    )
  );

  return jsonb_build_object(
    'success', true,
    'verification_id', p_verification_id,
    'status', p_status,
    'user_id', v_verification.user_id
  );
end;
$$;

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

-- !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
-- DEV/DEMO ONLY - NEVER RUN THIS SCRIPT ON PRODUCTION!
-- Description: Seeds 6 deterministic test accounts with known phone-derived
--              credentials matching SupabaseAuthRepository.signInWithDevPhone
--              and Supabase Phone OTP test numbers (880XXXXXXXXXX=123456).
-- Safe to re-run multiple times (idempotent).
--
-- Credentials for all demo accounts:
--   Phone:    880XXXXXXXXXX (without '+', confirmed for test OTP)
--   Test OTP: 123456 (configured in Supabase Phone Provider)
--   Email:    dev_<digits>@kaajlagbe.local
--   Password: DevKaajLagbe!<digits>
-- !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!

do $$
declare
  v_customer1_id uuid := '00000000-0000-0000-0000-000000000001'::uuid;
  v_customer2_id uuid := '00000000-0000-0000-0000-000000000002'::uuid;
  v_labour1_id   uuid := '00000000-0000-0000-0000-000000000003'::uuid;
  v_labour2_id   uuid := '00000000-0000-0000-0000-000000000004'::uuid;
  v_labour3_id   uuid := '00000000-0000-0000-0000-000000000005'::uuid;
  v_admin_id     uuid := '00000000-0000-0000-0000-000000000006'::uuid;

  v_skill_electrician uuid;
  v_skill_plumber     uuid;
  v_skill_cleaner     uuid;
  v_skill_painter     uuid;
  v_skill_gardener    uuid;
  v_skill_carpenter   uuid;
  v_skill_moving      uuid;
begin
  -- Resolve skill IDs from public.skills (seeded in migration 003)
  select id into v_skill_electrician from public.skills where name = 'Electrician';
  select id into v_skill_plumber     from public.skills where name = 'Plumber';
  select id into v_skill_cleaner     from public.skills where name = 'Cleaner';
  select id into v_skill_painter     from public.skills where name = 'Painter';
  select id into v_skill_gardener    from public.skills where name = 'Gardener';
  select id into v_skill_carpenter   from public.skills where name = 'Carpenter';
  select id into v_skill_moving      from public.skills where name = 'Moving Helper';

  -- ---------------------------------------------------------------------------
  -- 1. CUSTOMER #1: Rahim Uddin (01700000001 -> 8801700000001)
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_customer1_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801700000001@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801700000001', extensions.gen_salt('bf')),
    now(),
    '8801700000001',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "Rahim Uddin", "role": "customer", "phone": "8801700000001"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801700000001',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801700000001', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "Rahim Uddin", "role": "customer", "phone": "8801700000001"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_customer1_id::text, v_customer1_id,
    jsonb_build_object('sub', v_customer1_id::text, 'email', 'dev_8801700000001@kaajlagbe.local'),
    'email', 'dev_8801700000001@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'Rahim Uddin',
    phone = '+8801700000001',
    role = 'customer',
    account_status = 'approved',
    avatar_url = null
  where id = v_customer1_id;

  -- Approved identity verification record for Customer #1
  delete from public.identity_verifications where user_id = v_customer1_id;
  insert into public.identity_verifications (
    user_id, document_type, document_number, front_path, selfie_path,
    status, admin_id, created_at, reviewed_at
  ) values (
    v_customer1_id, 'nid', 'NID-19881029381',
    'demo/nid_rahim_front.jpg', 'demo/selfie_rahim.jpg',
    'approved', v_admin_id, now() - interval '2 days', now() - interval '1 day'
  );

  -- ---------------------------------------------------------------------------
  -- 2. CUSTOMER #2: Sadia Akter (01700000002 -> 8801700000002)
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_customer2_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801700000002@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801700000002', extensions.gen_salt('bf')),
    now(),
    '8801700000002',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "Sadia Akter", "role": "customer", "phone": "8801700000002"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801700000002',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801700000002', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "Sadia Akter", "role": "customer", "phone": "8801700000002"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_customer2_id::text, v_customer2_id,
    jsonb_build_object('sub', v_customer2_id::text, 'email', 'dev_8801700000002@kaajlagbe.local'),
    'email', 'dev_8801700000002@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'Sadia Akter',
    phone = '+8801700000002',
    role = 'customer',
    account_status = 'approved',
    avatar_url = null
  where id = v_customer2_id;

  -- ---------------------------------------------------------------------------
  -- 3. LABOUR #1: Karim Mia (01800000001 -> 8801800000001) [Electrician Master]
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_labour1_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801800000001@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801800000001', extensions.gen_salt('bf')),
    now(),
    '8801800000001',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "Karim Mia", "role": "labour", "phone": "8801800000001"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801800000001',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801800000001', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "Karim Mia", "role": "labour", "phone": "8801800000001"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_labour1_id::text, v_labour1_id,
    jsonb_build_object('sub', v_labour1_id::text, 'email', 'dev_8801800000001@kaajlagbe.local'),
    'email', 'dev_8801800000001@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'Karim Mia',
    phone = '+8801800000001',
    role = 'labour',
    account_status = 'approved'
  where id = v_labour1_id;

  -- Approved identity for Karim Mia
  delete from public.identity_verifications where user_id = v_labour1_id;
  insert into public.identity_verifications (
    user_id, document_type, document_number, front_path, back_path, selfie_path,
    status, admin_id, created_at, reviewed_at
  ) values (
    v_labour1_id, 'nid', 'NID-19924820194',
    'demo/nid_karim_front.jpg', 'demo/nid_karim_back.jpg', 'demo/selfie_karim.jpg',
    'approved', v_admin_id, now() - interval '5 days', now() - interval '4 days'
  );

  -- Labour Profile for Karim Mia
  insert into public.labour_profiles (user_id, experience, service_area, expected_wage, availability)
  values (
    v_labour1_id,
    '8 years, residential wiring and repair',
    'Mirpur, Dhaka',
    600,
    'Sat-Thu 09:00-18:00'
  ) on conflict (user_id) do update set
    experience = '8 years, residential wiring and repair',
    service_area = 'Mirpur, Dhaka',
    expected_wage = 600,
    availability = 'Sat-Thu 09:00-18:00';

  -- Labour Skills for Karim Mia (Scores & Badges)
  delete from public.labour_skills where labour_id = v_labour1_id;
  if v_skill_electrician is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour1_id, v_skill_electrician, 245.5, true);
  end if;
  if v_skill_plumber is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour1_id, v_skill_plumber, 212.0, true);
  end if;
  if v_skill_painter is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour1_id, v_skill_painter, 146.5, false);
  end if;

  -- ---------------------------------------------------------------------------
  -- 4. LABOUR #2: Jamal Hossain (01800000002 -> 8801800000002) [Cleaner & Gardener]
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_labour2_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801800000002@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801800000002', extensions.gen_salt('bf')),
    now(),
    '8801800000002',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "Jamal Hossain", "role": "labour", "phone": "8801800000002"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801800000002',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801800000002', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "Jamal Hossain", "role": "labour", "phone": "8801800000002"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_labour2_id::text, v_labour2_id,
    jsonb_build_object('sub', v_labour2_id::text, 'email', 'dev_8801800000002@kaajlagbe.local'),
    'email', 'dev_8801800000002@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'Jamal Hossain',
    phone = '+8801800000002',
    role = 'labour',
    account_status = 'approved'
  where id = v_labour2_id;

  -- Approved identity for Jamal Hossain
  delete from public.identity_verifications where user_id = v_labour2_id;
  insert into public.identity_verifications (
    user_id, document_type, document_number, front_path, selfie_path,
    status, admin_id, created_at, reviewed_at
  ) values (
    v_labour2_id, 'nid', 'NID-19907162534',
    'demo/nid_jamal_front.jpg', 'demo/selfie_jamal.jpg',
    'approved', v_admin_id, now() - interval '3 days', now() - interval '2 days'
  );

  -- Labour Profile for Jamal Hossain
  insert into public.labour_profiles (user_id, experience, service_area, expected_wage, availability)
  values (
    v_labour2_id,
    '5 years in residential cleaning and terrace gardening',
    'Dhanmondi, Dhaka',
    400,
    'Sat-Fri 08:00-17:00'
  ) on conflict (user_id) do update set
    experience = '5 years in residential cleaning and terrace gardening',
    service_area = 'Dhanmondi, Dhaka',
    expected_wage = 400,
    availability = 'Sat-Fri 08:00-17:00';

  -- Labour Skills for Jamal Hossain
  delete from public.labour_skills where labour_id = v_labour2_id;
  if v_skill_cleaner is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour2_id, v_skill_cleaner, 120.0, false);
  end if;
  if v_skill_gardener is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour2_id, v_skill_gardener, 205.0, true);
  end if;

  -- ---------------------------------------------------------------------------
  -- 5. LABOUR #3: Nasir Ahmed (01800000003 -> 8801800000003) [Pending Admin Review Demo]
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_labour3_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801800000003@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801800000003', extensions.gen_salt('bf')),
    now(),
    '8801800000003',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "Nasir Ahmed", "role": "labour", "phone": "8801800000003"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801800000003',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801800000003', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "Nasir Ahmed", "role": "labour", "phone": "8801800000003"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_labour3_id::text, v_labour3_id,
    jsonb_build_object('sub', v_labour3_id::text, 'email', 'dev_8801800000003@kaajlagbe.local'),
    'email', 'dev_8801800000003@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'Nasir Ahmed',
    phone = '+8801800000003',
    role = 'labour',
    account_status = 'pending_verification'
  where id = v_labour3_id;

  -- Pending identity verification record for Nasir Ahmed (for Admin Desk Review Demo)
  delete from public.identity_verifications where user_id = v_labour3_id;
  insert into public.identity_verifications (
    user_id, document_type, document_number, front_path, back_path, selfie_path,
    status, admin_id, created_at, reviewed_at
  ) values (
    v_labour3_id, 'nid', 'NID-19957382910',
    'demo/nid_nasir_front.jpg', 'demo/nid_nasir_back.jpg', 'demo/selfie_nasir.jpg',
    'pending', null, now() - interval '2 hours', null
  );

  -- Labour Profile for Nasir Ahmed
  insert into public.labour_profiles (user_id, experience, service_area, expected_wage, availability)
  values (
    v_labour3_id,
    '3 years moving helper & carpenter',
    'Uttara, Dhaka',
    350,
    'Everyday 09:00-20:00'
  ) on conflict (user_id) do update set
    experience = '3 years moving helper & carpenter',
    service_area = 'Uttara, Dhaka',
    expected_wage = 350,
    availability = 'Everyday 09:00-20:00';

  delete from public.labour_skills where labour_id = v_labour3_id;
  if v_skill_moving is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour3_id, v_skill_moving, 0, false);
  end if;
  if v_skill_carpenter is not null then
    insert into public.labour_skills (labour_id, skill_id, score, badge_active)
    values (v_labour3_id, v_skill_carpenter, 0, false);
  end if;

  -- ---------------------------------------------------------------------------
  -- 6. ADMIN: KaajLagbe Admin (01900000001 -> 8801900000001) [Admin Web Portal]
  -- ---------------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, phone, phone_confirmed_at,
    confirmation_token, recovery_token, email_change, email_change_token_new,
    raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  ) values (
    v_admin_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'dev_8801900000001@kaajlagbe.local',
    extensions.crypt('DevKaajLagbe!8801900000001', extensions.gen_salt('bf')),
    now(),
    '8801900000001',
    now(),
    '', '', '', '',
    '{"provider": "phone", "providers": ["email", "phone"]}'::jsonb,
    '{"full_name": "KaajLagbe Admin", "role": "admin", "phone": "8801900000001"}'::jsonb,
    now(), now()
  ) on conflict (id) do update set
    phone = '8801900000001',
    phone_confirmed_at = now(),
    confirmation_token = '',
    recovery_token = '',
    email_change = '',
    email_change_token_new = '',
    encrypted_password = extensions.crypt('DevKaajLagbe!8801900000001', extensions.gen_salt('bf')),
    raw_user_meta_data = '{"full_name": "KaajLagbe Admin", "role": "admin", "phone": "8801900000001"}'::jsonb,
    email_confirmed_at = now();

  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (
    v_admin_id::text, v_admin_id,
    jsonb_build_object('sub', v_admin_id::text, 'email', 'dev_8801900000001@kaajlagbe.local'),
    'email', 'dev_8801900000001@kaajlagbe.local', now(), now(), now()
  ) on conflict (provider, provider_id) do update set last_sign_in_at = now();

  update public.users set
    full_name = 'KaajLagbe Admin',
    phone = '+8801900000001',
    role = 'admin',
    account_status = 'approved'
  where id = v_admin_id;

  -- ---------------------------------------------------------------------------
  -- 7. DEMO JOBS FOR RAHIM (Customer #1)
  -- ---------------------------------------------------------------------------
  if v_skill_electrician is not null then
    insert into public.jobs (
      id, customer_id, title, description, skill_id, location,
      work_date, start_time, end_time, budget, instructions, status
    ) values (
      '10000000-0000-0000-0000-000000000001'::uuid,
      v_customer1_id,
      'Ceiling Fan & Main Switchboard Repair',
      'Living room ceiling fan regulator sparked and main switchboard needs inspection.',
      v_skill_electrician,
      'Mirpur 10, Dhaka',
      current_date + 1,
      '10:00',
      '12:00',
      700,
      'Please bring insulated pliers and voltage tester.',
      'open'
    ) on conflict (id) do nothing;
  end if;

  if v_skill_plumber is not null then
    insert into public.jobs (
      id, customer_id, title, description, skill_id, location,
      work_date, start_time, end_time, budget, instructions, status
    ) values (
      '10000000-0000-0000-0000-000000000002'::uuid,
      v_customer1_id,
      'Kitchen Sink Pipe Leak Fix',
      'Water leaking under the kitchen sink trap.',
      v_skill_plumber,
      'Mirpur 11, Dhaka',
      current_date + 2,
      '14:00',
      '16:00',
      550,
      'Ring bell on 3rd floor.',
      'open'
    ) on conflict (id) do nothing;
  end if;

  if v_skill_cleaner is not null then
    insert into public.jobs (
      id, customer_id, title, description, skill_id, location,
      work_date, start_time, end_time, budget, instructions, status
    ) values (
      '10000000-0000-0000-0000-000000000003'::uuid,
      v_customer1_id,
      '2-Bedroom Apartment Deep Cleaning',
      'Full floor scrubbing, balcony wash, and kitchen hood degreasing.',
      v_skill_cleaner,
      'Dhanmondi 27, Dhaka',
      current_date + 3,
      '09:00',
      '13:00',
      1200,
      'Cleaning supplies are available at home.',
      'open'
    ) on conflict (id) do nothing;
  end if;

end $$;

-- ==============================================================================
-- Migration: 20261104000006_create_bookings_and_work_breaks.sql
-- ==============================================================================
create extension if not exists btree_gist;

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

-- ==============================================================================
-- Migration: 20261104000007_create_work_sessions_and_checkin_rpcs.sql
-- ==============================================================================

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

create table if not exists public.booking_checkin_codes (
  booking_id uuid primary key references public.bookings(id) on delete cascade,
  otp_code text not null,
  qr_payload text not null,
  failed_attempts int not null default 0,
  max_attempts int not null default 5,
  created_at timestamptz not null default now()
);

alter table public.booking_checkin_codes enable row level security;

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

-- ==============================================================================
-- Migration: 20261104000008_create_skill_votes_and_scoring.sql
-- ==============================================================================

alter table public.labour_skills
  add column if not exists baseline_score numeric not null default 0;

-- Sync Karim Mia's historical demo baseline scores so recalculation preserves 245.5 / 212.0 / 146.5
update public.labour_skills ls
set baseline_score = ls.score
from public.users u
where ls.labour_id = u.id
  and u.id = '00000000-0000-0000-0000-000000000003'::uuid
  and ls.baseline_score = 0
  and ls.score > 0;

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

create or replace function public.enforce_labour_skills_immutability()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return new;
  end if;

  if current_setting('app.skill_vote_rpc', true) = 'true' then
    return new;
  end if;

  if exists (select 1 from public.users where id = auth.uid() and role = 'admin') then
    return new;
  end if;

  if new.score is distinct from old.score or new.badge_active is distinct from old.badge_active then
    raise exception 'Unauthorized: Skill score and badge status are calculated strictly server-side.';
  end if;

  return new;
end;
$$;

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

-- ==============================================================================
-- Migration: 20261104000009_create_complaints_and_disputes.sql
-- ==============================================================================

create table if not exists public.complaints (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  complainant_id uuid not null references public.users(id) on delete cascade,
  against_id uuid not null references public.users(id) on delete cascade,
  category text not null check (
    category in (
      'poor_quality',
      'misrepresented_skill',
      'worker_substitution',
      'incomplete_work',
      'violated_terms',
      'fraud_payment',
      'harassment_safety',
      'other'
    )
  ),
  reason text not null,
  status text not null default 'submitted' check (
    status in (
      'submitted',
      'under_review',
      'awaiting_response',
      'decision_issued',
      'appealed',
      'closed'
    )
  ),
  decision text check (decision in ('no_violation', 'partial', 'confirmed')),
  decision_note text,
  decided_by uuid references public.users(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (complainant_id <> against_id)
);

create index if not exists idx_complaints_booking on public.complaints(booking_id);
create index if not exists idx_complaints_complainant on public.complaints(complainant_id);
create index if not exists idx_complaints_against on public.complaints(against_id);
create index if not exists idx_complaints_status on public.complaints(status);

drop trigger if exists set_complaints_updated_at on public.complaints;
create trigger set_complaints_updated_at
  before update on public.complaints
  for each row execute function public.handle_updated_at();

alter table public.complaints enable row level security;

drop policy if exists "Booking participants and admins can view complaints" on public.complaints;
create policy "Booking participants and admins can view complaints"
  on public.complaints for select
  using (
    complainant_id = auth.uid()
    or against_id = auth.uid()
    or public.is_admin()
  );

create table if not exists public.complaint_evidence (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  uploaded_by uuid not null references public.users(id) on delete cascade,
  file_path text not null,
  kind text not null default 'photo' check (kind in ('photo', 'document', 'screenshot')),
  created_at timestamptz not null default now()
);

create index if not exists idx_complaint_evidence_complaint on public.complaint_evidence(complaint_id);

alter table public.complaint_evidence enable row level security;

drop policy if exists "Complaint participants and admins can view evidence" on public.complaint_evidence;
create policy "Complaint participants and admins can view evidence"
  on public.complaint_evidence for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.complaints c
      where c.id = complaint_id
        and (c.complainant_id = auth.uid() or c.against_id = auth.uid())
    )
  );

create table if not exists public.complaint_responses (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  responder_id uuid not null references public.users(id) on delete cascade,
  message text not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_complaint_responses_complaint on public.complaint_responses(complaint_id);

alter table public.complaint_responses enable row level security;

drop policy if exists "Complaint participants and admins can view responses" on public.complaint_responses;
create policy "Complaint participants and admins can view responses"
  on public.complaint_responses for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.complaints c
      where c.id = complaint_id
        and (c.complainant_id = auth.uid() or c.against_id = auth.uid())
    )
  );

create table if not exists public.appeals (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  appellant_id uuid not null references public.users(id) on delete cascade,
  reason text not null,
  status text not null default 'pending' check (status in ('pending', 'reviewed', 'rejected')),
  created_at timestamptz not null default now()
);

create index if not exists idx_appeals_complaint on public.appeals(complaint_id);

alter table public.appeals enable row level security;

drop policy if exists "Complaint participants and admins can view appeals" on public.appeals;
create policy "Complaint participants and admins can view appeals"
  on public.appeals for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.complaints c
      where c.id = complaint_id
        and (c.complainant_id = auth.uid() or c.against_id = auth.uid())
    )
  );

insert into storage.buckets (id, name, public)
values ('complaint-evidence', 'complaint-evidence', false)
on conflict (id) do nothing;

drop policy if exists "Users can upload own complaint evidence" on storage.objects;
create policy "Users can upload own complaint evidence"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'complaint-evidence'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Participants and admins can view complaint evidence objects" on storage.objects;
create policy "Participants and admins can view complaint evidence objects"
  on storage.objects for select
  to authenticated
  using (
    bucket_id = 'complaint-evidence'
    and (
      public.is_admin()
      or (storage.foldername(name))[1] = auth.uid()::text
      or exists (
        select 1 from public.complaint_evidence ce
        join public.complaints c on c.id = ce.complaint_id
        where ce.file_path = name
          and (c.complainant_id = auth.uid() or c.against_id = auth.uid())
      )
    )
  );

create or replace function public.submit_complaint(
  p_booking_id uuid,
  p_category text,
  p_reason text,
  p_evidence_paths text[] default '{}'
)
returns public.complaints
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_booking public.bookings;
  v_against_id uuid;
  v_complaint public.complaints;
  v_path text;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Reason is required to file a complaint.';
  end if;

  if p_category not in (
    'poor_quality',
    'misrepresented_skill',
    'worker_substitution',
    'incomplete_work',
    'violated_terms',
    'fraud_payment',
    'harassment_safety',
    'other'
  ) then
    raise exception 'Invalid complaint category.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_booking.customer_id <> v_user_id and v_booking.labour_id <> v_user_id then
    raise exception 'Unauthorized: You can only file a complaint for your own booking.';
  end if;

  v_against_id := case
    when v_booking.customer_id = v_user_id then v_booking.labour_id
    else v_booking.customer_id
  end;

  insert into public.complaints (
    booking_id,
    complainant_id,
    against_id,
    category,
    reason,
    status
  )
  values (
    p_booking_id,
    v_user_id,
    v_against_id,
    p_category,
    trim(p_reason),
    'submitted'
  )
  returning * into v_complaint;

  if p_evidence_paths is not null then
    foreach v_path in array p_evidence_paths loop
      if trim(coalesce(v_path, '')) <> '' then
        insert into public.complaint_evidence (complaint_id, uploaded_by, file_path, kind)
        values (v_complaint.id, v_user_id, trim(v_path), 'photo');
      end if;
    end loop;
  end if;

  perform set_config('app.booking_rpc', 'true', true);
  update public.bookings
  set status = 'disputed'
  where id = p_booking_id
    and status <> 'disputed';

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_user_id,
    'submit_complaint',
    'complaint',
    v_complaint.id::text,
    jsonb_build_object('booking_id', p_booking_id, 'category', p_category)
  );

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_against_id,
    'New Complaint Filed',
    'A complaint has been filed regarding booking ' || p_booking_id::text || '. Please review and respond.',
    'complaint_submitted',
    jsonb_build_object('complaint_id', v_complaint.id, 'booking_id', p_booking_id)
  );

  return v_complaint;
end;
$$;

create or replace function public.respond_to_complaint(
  p_complaint_id uuid,
  p_message text
)
returns public.complaint_responses
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_complaint public.complaints;
  v_response public.complaint_responses;
  v_notify_id uuid;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_message is null or trim(p_message) = '' then
    raise exception 'Response message cannot be empty.';
  end if;

  select * into v_complaint
  from public.complaints
  where id = p_complaint_id;

  if v_complaint.id is null then
    raise exception 'Complaint not found.';
  end if;

  if v_complaint.complainant_id <> v_user_id and v_complaint.against_id <> v_user_id then
    raise exception 'Unauthorized: Only booking participants can respond to this complaint.';
  end if;

  insert into public.complaint_responses (complaint_id, responder_id, message)
  values (p_complaint_id, v_user_id, trim(p_message))
  returning * into v_response;

  if v_complaint.status in ('submitted', 'awaiting_response') then
    update public.complaints
    set status = 'under_review'
    where id = p_complaint_id;
  end if;

  v_notify_id := case
    when v_user_id = v_complaint.complainant_id then v_complaint.against_id
    else v_complaint.complainant_id
  end;

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_notify_id,
    'New Complaint Response',
    'A response was added to your complaint.',
    'complaint_response',
    jsonb_build_object('complaint_id', p_complaint_id)
  );

  return v_response;
end;
$$;

create or replace function public.admin_issue_decision(
  p_complaint_id uuid,
  p_decision text,
  p_decision_note text,
  p_new_status text default 'decision_issued'
)
returns public.complaints
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_complaint public.complaints;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can issue complaint decisions.';
  end if;

  if p_decision not in ('no_violation', 'partial', 'confirmed') then
    raise exception 'Invalid decision: Must be no_violation, partial, or confirmed.';
  end if;

  if p_new_status not in ('decision_issued', 'closed') then
    raise exception 'Invalid status: Must be decision_issued or closed.';
  end if;

  if p_decision_note is null or trim(p_decision_note) = '' then
    raise exception 'Decision note is required.';
  end if;

  select * into v_complaint
  from public.complaints
  where id = p_complaint_id;

  if v_complaint.id is null then
    raise exception 'Complaint not found.';
  end if;

  update public.complaints
  set decision = p_decision,
      decision_note = trim(p_decision_note),
      decided_by = v_admin_id,
      decided_at = now(),
      status = p_new_status
  where id = p_complaint_id
  returning * into v_complaint;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'admin_issue_decision',
    'complaint',
    p_complaint_id::text,
    jsonb_build_object(
      'decision', p_decision,
      'status', p_new_status,
      'decision_note', trim(p_decision_note)
    )
  );

  insert into public.notifications (user_id, title, body, type, data)
  values
    (
      v_complaint.complainant_id,
      'Complaint Decision Issued',
      'An administrator issued a decision (' || p_decision || ') on your complaint.',
      'complaint_decision',
      jsonb_build_object('complaint_id', p_complaint_id, 'decision', p_decision)
    ),
    (
      v_complaint.against_id,
      'Complaint Decision Issued',
      'An administrator issued a decision (' || p_decision || ') on a complaint involving you.',
      'complaint_decision',
      jsonb_build_object('complaint_id', p_complaint_id, 'decision', p_decision)
    );

  return v_complaint;
end;
$$;

create or replace function public.appeal_decision(
  p_complaint_id uuid,
  p_reason text
)
returns public.appeals
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_complaint public.complaints;
  v_appeal public.appeals;
begin
  if v_user_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Appeal reason is required.';
  end if;

  select * into v_complaint
  from public.complaints
  where id = p_complaint_id;

  if v_complaint.id is null then
    raise exception 'Complaint not found.';
  end if;

  if v_complaint.complainant_id <> v_user_id and v_complaint.against_id <> v_user_id then
    raise exception 'Unauthorized: Only booking participants can appeal this decision.';
  end if;

  if v_complaint.status <> 'decision_issued' then
    raise exception 'Invalid status: Only issued decisions can be appealed.';
  end if;

  insert into public.appeals (complaint_id, appellant_id, reason, status)
  values (p_complaint_id, v_user_id, trim(p_reason), 'pending')
  returning * into v_appeal;

  update public.complaints
  set status = 'appealed'
  where id = p_complaint_id;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_user_id,
    'appeal_decision',
    'complaint',
    p_complaint_id::text,
    jsonb_build_object('appeal_id', v_appeal.id, 'reason', trim(p_reason))
  );

  return v_appeal;
end;
$$;

-- ==============================================================================
-- Migration: 20261104000010_create_penalties_and_suspension.sql
-- ==============================================================================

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

-- ==============================================================================
-- Migration: 20261104000011_create_payment_sandbox.sql
-- Description: Phase 8 part 1: Secure Payment (Sandbox) simulation tables,
--   immutability triggers, RLS, and server-side RPCs:
--   create_sandbox_payment, release_payout_sandbox, admin_issue_refund.
--   No real money is held or moved in this demo.
-- ==============================================================================

-- 1. Payments Table
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  customer_id uuid not null references public.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending', 'paid', 'failed', 'refunded')),
  idempotency_key text not null unique,
  provider_ref text,
  provider_method text not null default 'bkash',
  simulated boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_payments_booking on public.payments(booking_id);
create index if not exists idx_payments_customer on public.payments(customer_id);
create unique index if not exists idx_payments_one_paid_per_booking
  on public.payments(booking_id) where status in ('pending', 'paid', 'refunded');

drop trigger if exists set_payments_updated_at on public.payments;
create trigger set_payments_updated_at
  before update on public.payments
  for each row execute function public.handle_updated_at();

-- 2. Payouts Table (Simulated)
create table if not exists public.payouts (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references public.bookings(id) on delete cascade,
  labour_id uuid not null references public.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending', 'released', 'held')),
  simulated boolean not null default true,
  hold_reason text,
  released_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_payouts_labour on public.payouts(labour_id);
create index if not exists idx_payouts_status on public.payouts(status);

drop trigger if exists set_payouts_updated_at on public.payouts;
create trigger set_payouts_updated_at
  before update on public.payouts
  for each row execute function public.handle_updated_at();

-- 3. Refunds Table
create table if not exists public.refunds (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references public.payments(id) on delete cascade,
  booking_id uuid not null references public.bookings(id) on delete cascade,
  reason text not null,
  decided_by uuid not null references public.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create index if not exists idx_refunds_booking on public.refunds(booking_id);

-- 4. Immutability Guard: Clients cannot write payment/payout/refund status directly
create or replace function public.enforce_payment_immutability()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if current_setting('app.payment_rpc', true) = 'true' or auth.uid() is null then
    return new;
  end if;

  raise exception 'Unauthorized: Payment and payout records can only be modified via server-side RPCs.';
end;
$$;

drop trigger if exists trg_enforce_payments_immutability on public.payments;
create trigger trg_enforce_payments_immutability
  before insert or update on public.payments
  for each row execute function public.enforce_payment_immutability();

drop trigger if exists trg_enforce_payouts_immutability on public.payouts;
create trigger trg_enforce_payouts_immutability
  before insert or update on public.payouts
  for each row execute function public.enforce_payment_immutability();

drop trigger if exists trg_enforce_refunds_immutability on public.refunds;
create trigger trg_enforce_refunds_immutability
  before insert or update on public.refunds
  for each row execute function public.enforce_payment_immutability();

-- 5. RLS Policies (Read-only for parties and admins; zero client write policies)
alter table public.payments enable row level security;
alter table public.payouts enable row level security;
alter table public.refunds enable row level security;

drop policy if exists "Booking parties and admins can view payments" on public.payments;
create policy "Booking parties and admins can view payments"
  on public.payments for select
  using (
    customer_id = auth.uid()
    or public.is_admin()
    or exists (
      select 1 from public.bookings b
      where b.id = payments.booking_id and b.labour_id = auth.uid()
    )
  );

drop policy if exists "Labour, booking customer, and admins can view payouts" on public.payouts;
create policy "Labour, booking customer, and admins can view payouts"
  on public.payouts for select
  using (
    labour_id = auth.uid()
    or public.is_admin()
    or exists (
      select 1 from public.bookings b
      where b.id = payouts.booking_id and b.customer_id = auth.uid()
    )
  );

drop policy if exists "Booking parties and admins can view refunds" on public.refunds;
create policy "Booking parties and admins can view refunds"
  on public.refunds for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.bookings b
      where b.id = refunds.booking_id
        and (b.customer_id = auth.uid() or b.labour_id = auth.uid())
    )
  );

-- 6. RPC: create_sandbox_payment
-- Customer sees agreed amount first; one payment per booking;
-- duplicate idempotency_key returns existing row (never double-charges);
-- failed outcome is never marked paid.
create or replace function public.create_sandbox_payment(
  p_booking_id uuid,
  p_idempotency_key text,
  p_provider_method text default 'bkash',
  p_simulate_outcome text default 'success'
)
returns public.payments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_customer_id uuid := auth.uid();
  v_customer_status text;
  v_existing public.payments;
  v_booking public.bookings;
  v_amount numeric(10,2);
  v_status text;
  v_provider_ref text;
  v_payment public.payments;
begin
  if v_customer_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  if p_idempotency_key is null or trim(p_idempotency_key) = '' then
    raise exception 'Idempotency key is required.';
  end if;

  if p_simulate_outcome not in ('success', 'failed') then
    raise exception 'Invalid simulated outcome: Must be success or failed.';
  end if;

  -- Idempotency check: return existing row if key was already used
  select * into v_existing
  from public.payments
  where idempotency_key = trim(p_idempotency_key);

  if v_existing.id is not null then
    if v_existing.customer_id <> v_customer_id and not public.is_admin() then
      raise exception 'Unauthorized: Idempotency key belongs to another user.';
    end if;
    return v_existing;
  end if;

  select account_status into v_customer_status
  from public.users
  where id = v_customer_id;

  if v_customer_status is distinct from 'approved' then
    raise exception 'Unauthorized: Only approved accounts can initiate payments.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_booking.customer_id <> v_customer_id then
    raise exception 'Unauthorized: Only the booking customer can pay for this booking.';
  end if;

  if v_booking.status in ('cancelled', 'disputed') then
    raise exception 'Invalid booking state: Cannot pay for a cancelled or disputed booking.';
  end if;

  -- One active/paid payment per booking
  if exists (
    select 1 from public.payments
    where booking_id = p_booking_id
      and status in ('pending', 'paid', 'refunded')
  ) then
    raise exception 'Duplicate payment: A payment already exists for this booking.';
  end if;

  v_amount := v_booking.agreed_price;
  if v_amount is null or v_amount <= 0 then
    raise exception 'Invalid booking amount.';
  end if;

  perform set_config('app.payment_rpc', 'true', true);

  if p_simulate_outcome = 'failed' then
    v_status := 'failed';
    v_provider_ref := 'SIM-FAIL-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
  else
    v_status := 'paid';
    v_provider_ref := 'SIM-OK-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
  end if;

  insert into public.payments (
    booking_id,
    customer_id,
    amount,
    status,
    idempotency_key,
    provider_ref,
    provider_method,
    simulated
  )
  values (
    p_booking_id,
    v_customer_id,
    v_amount,
    v_status,
    trim(p_idempotency_key),
    v_provider_ref,
    coalesce(nullif(trim(p_provider_method), ''), 'bkash'),
    true
  )
  returning * into v_payment;

  if v_status = 'paid' then
    insert into public.payouts (
      booking_id,
      labour_id,
      amount,
      status,
      simulated
    )
    values (
      p_booking_id,
      v_booking.labour_id,
      v_amount,
      'pending',
      true
    )
    on conflict (booking_id) do nothing;

    insert into public.notifications (user_id, title, body, type, data)
    values (
      v_booking.labour_id,
      'Sandbox Payment Recorded',
      'Customer completed a simulated payment of BDT ' || v_amount::text || ' for your booking.',
      'payment_sandbox',
      jsonb_build_object('booking_id', p_booking_id, 'payment_id', v_payment.id, 'amount', v_amount)
    );
  end if;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_customer_id,
    'create_sandbox_payment',
    'payment',
    v_payment.id::text,
    jsonb_build_object(
      'booking_id', p_booking_id,
      'amount', v_amount,
      'status', v_status,
      'provider_method', v_payment.provider_method,
      'simulated', true
    )
  );

  return v_payment;
end;
$$;

-- 7. RPC: release_payout_sandbox
-- Releases simulated payout only after booking is completed and has no open complaint.
-- Held while disputed.
create or replace function public.release_payout_sandbox(
  p_booking_id uuid
)
returns public.payouts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor_id uuid := auth.uid();
  v_booking public.bookings;
  v_payment public.payments;
  v_payout public.payouts;
  v_has_open_complaint boolean := false;
begin
  if v_actor_id is null then
    raise exception 'Unauthorized: Authentication required.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id;

  if v_booking.id is null then
    raise exception 'Booking not found.';
  end if;

  if v_actor_id <> v_booking.customer_id
     and v_actor_id <> v_booking.labour_id
     and not public.is_admin() then
    raise exception 'Unauthorized: Only booking parties or admins can release payout.';
  end if;

  select * into v_payment
  from public.payments
  where booking_id = p_booking_id
    and status = 'paid'
  limit 1;

  if v_payment.id is null then
    raise exception 'No paid sandbox payment found for this booking.';
  end if;

  select * into v_payout
  from public.payouts
  where booking_id = p_booking_id;

  if v_payout.id is null then
    raise exception 'Payout record not found.';
  end if;

  if v_payout.status = 'released' then
    return v_payout;
  end if;

  select exists (
    select 1 from public.complaints c
    where c.booking_id = p_booking_id
      and c.status in ('open', 'under_review', 'appealed')
  ) into v_has_open_complaint;

  perform set_config('app.payment_rpc', 'true', true);

  if v_has_open_complaint or v_booking.status = 'disputed' then
    update public.payouts
    set status = 'held',
        hold_reason = 'Held due to active dispute or open complaint.'
    where id = v_payout.id
    returning * into v_payout;

    insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
    values (
      v_actor_id,
      'payout_held_dispute',
      'payout',
      v_payout.id::text,
      jsonb_build_object('booking_id', p_booking_id, 'reason', v_payout.hold_reason)
    );

    return v_payout;
  end if;

  if v_booking.status <> 'completed' then
    raise exception 'Booking not completed: Payout can only be released after booking completion.';
  end if;

  update public.payouts
  set status = 'released',
      hold_reason = null,
      released_at = now()
  where id = v_payout.id
  returning * into v_payout;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_actor_id,
    'release_payout_sandbox',
    'payout',
    v_payout.id::text,
    jsonb_build_object('booking_id', p_booking_id, 'labour_id', v_payout.labour_id, 'amount', v_payout.amount)
  );

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_payout.labour_id,
    'Sandbox Payout Released',
    'Simulated payout of BDT ' || v_payout.amount::text || ' has been marked released.',
    'payout_released',
    jsonb_build_object('booking_id', p_booking_id, 'payout_id', v_payout.id, 'amount', v_payout.amount)
  );

  return v_payout;
end;
$$;

-- 8. RPC: admin_issue_refund
create or replace function public.admin_issue_refund(
  p_payment_id uuid,
  p_reason text
)
returns public.refunds
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin_id uuid := auth.uid();
  v_payment public.payments;
  v_booking public.bookings;
  v_refund public.refunds;
begin
  if not public.is_admin() then
    raise exception 'Unauthorized: Only administrators can issue refunds.';
  end if;

  if p_reason is null or trim(p_reason) = '' then
    raise exception 'Refund reason is required.';
  end if;

  select * into v_payment
  from public.payments
  where id = p_payment_id;

  if v_payment.id is null then
    raise exception 'Payment not found.';
  end if;

  if v_payment.status <> 'paid' then
    raise exception 'Only paid payments can be refunded.';
  end if;

  select * into v_booking
  from public.bookings
  where id = v_payment.booking_id;

  perform set_config('app.payment_rpc', 'true', true);

  update public.payments
  set status = 'refunded'
  where id = p_payment_id;

  update public.payouts
  set status = 'held',
      hold_reason = 'Refunded: ' || trim(p_reason)
  where booking_id = v_payment.booking_id
    and status in ('pending', 'held');

  insert into public.refunds (
    payment_id,
    booking_id,
    reason,
    decided_by
  )
  values (
    p_payment_id,
    v_payment.booking_id,
    trim(p_reason),
    v_admin_id
  )
  returning * into v_refund;

  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (
    v_admin_id,
    'admin_issue_refund',
    'refund',
    v_refund.id::text,
    jsonb_build_object(
      'payment_id', p_payment_id,
      'booking_id', v_payment.booking_id,
      'amount', v_payment.amount,
      'reason', trim(p_reason)
    )
  );

  insert into public.notifications (user_id, title, body, type, data)
  values (
    v_payment.customer_id,
    'Sandbox Refund Issued',
    'An administrator issued a simulated refund of BDT ' || v_payment.amount::text || ': ' || trim(p_reason),
    'payment_refunded',
    jsonb_build_object('payment_id', p_payment_id, 'refund_id', v_refund.id)
  );

  if v_booking.labour_id is not null then
    insert into public.notifications (user_id, title, body, type, data)
    values (
      v_booking.labour_id,
      'Booking Payment Refunded',
      'The sandbox payment for booking ' || v_payment.booking_id::text || ' was refunded: ' || trim(p_reason),
      'payment_refunded',
      jsonb_build_object('payment_id', p_payment_id, 'refund_id', v_refund.id)
    );
  end if;

  return v_refund;
end;
$$;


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


-- ==============================================================================
-- VERIFICATION QUERIES
-- ==============================================================================
select 'users_count' as metric, count(*)::text as value from public.users
union all
select 'skills_count' as metric, count(*)::text as value from public.skills
union all
select 'jobs_count' as metric, count(*)::text as value from public.jobs
union all
select 'bucket_' || id as metric, case when public then 'public' else 'private' end as value
from storage.buckets where id in ('avatars', 'identity-documents')
order by metric;

select id, phone, full_name, role, account_status
from public.users
where id in (
  '00000000-0000-0000-0000-000000000001'::uuid,
  '00000000-0000-0000-0000-000000000002'::uuid,
  '00000000-0000-0000-0000-000000000003'::uuid,
  '00000000-0000-0000-0000-000000000004'::uuid,
  '00000000-0000-0000-0000-000000000005'::uuid,
  '00000000-0000-0000-0000-000000000006'::uuid
) order by id;
