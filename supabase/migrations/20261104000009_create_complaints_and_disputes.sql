-- ==============================================================================
-- Migration: 20261104000009_create_complaints_and_disputes.sql
-- Description: Phase 7 part 1 backend: complaints, complaint_evidence,
--   complaint_responses, appeals, private storage bucket 'complaint-evidence',
--   strict participant/admin RLS, and server-side complaint RPCs.
--   Note: An unproven complaint ('no_violation') NEVER creates an automatic penalty.
-- ==============================================================================

-- 1. Complaints Table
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

-- 2. Complaint Evidence Table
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

-- 3. Complaint Responses Table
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

-- 4. Appeals Table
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

-- 5. Private Storage Bucket: complaint-evidence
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

-- 6. RPC: submit_complaint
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

  -- Mark booking disputed while complaint is open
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

-- 7. RPC: respond_to_complaint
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

-- 8. RPC: admin_issue_decision (Admin only; no automatic penalty on no_violation)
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

  -- Notify both parties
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

-- 9. RPC: appeal_decision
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
