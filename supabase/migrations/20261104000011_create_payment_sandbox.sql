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
