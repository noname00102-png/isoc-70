-- DRAFT ONLY — NOT APPLIED
-- Multi-province foundation for ISOC 70.
-- Target: Supabase project fbehuqojyebgaeoxubud
-- This file is intentionally a design-stage migration. Review policies, triggers,
-- SECURITY DEFINER functions, storage policies, and all foreign-key paths before execution.
-- Existing production data is assigned to Mukdahan (province code MDH) in the eventual
-- controlled migration. Do not run until a backup and an approved cutover plan exist.

begin;

create table if not exists public.provinces (
  id uuid primary key default gen_random_uuid(),
  province_code text not null unique,
  province_name text not null,
  status text not null default 'active' check (status in ('pending','active','suspended')),
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  approved_by uuid references auth.users(id)
);

create table if not exists public.central_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.province_memberships (
  id uuid primary key default gen_random_uuid(),
  province_id uuid not null references public.provinces(id),
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('province_admin','recorder','executive','viewer')),
  status text not null default 'active' check (status in ('pending','active','suspended')),
  created_at timestamptz not null default now(),
  unique (province_id,user_id)
);

create table if not exists public.province_join_requests (
  id uuid primary key default gen_random_uuid(),
  province_name text not null,
  province_code text not null,
  requested_by uuid not null references auth.users(id),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now()
);

create table if not exists public.province_settings (
  province_id uuid primary key references public.provinces(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

-- Stable Mukdahan identity; idempotent seed. Existing records are backfilled to this row.
insert into public.provinces (province_code, province_name, status)
values ('MDH', 'มุกดาหาร', 'active')
on conflict (province_code) do update
set province_name = excluded.province_name;

-- Tenant-owned tables. Add nullable first, backfill, then enforce NOT NULL in a
-- separately reviewed validation step after all existing records are accounted for.
alter table public.personnel add column if not exists province_id uuid references public.provinces(id);
alter table public.vehicles add column if not exists province_id uuid references public.provinces(id);
alter table public.projects add column if not exists province_id uuid references public.provinces(id);
alter table public.plans add column if not exists province_id uuid references public.provinces(id);
alter table public.fuel_transactions add column if not exists province_id uuid references public.provinces(id);
alter table public.allowance_transactions add column if not exists province_id uuid references public.provinces(id);
alter table public.personnel_duty_cycles add column if not exists province_id uuid references public.provinces(id);
alter table public.personnel_orders add column if not exists province_id uuid references public.provinces(id);
alter table public.audit_logs add column if not exists province_id uuid references public.provinces(id);
alter table public.fuel_allocations add column if not exists province_id uuid references public.provinces(id);
alter table public.fuel_refills add column if not exists province_id uuid references public.provinces(id);
alter table public.fuel_diesel_prices add column if not exists province_id uuid references public.provinces(id);
alter table public.vehicle_usage_periods add column if not exists province_id uuid references public.provinces(id);
alter table public.vehicle_usage_logs add column if not exists province_id uuid references public.provinces(id);
alter table public.vehicle_driver_roster add column if not exists province_id uuid references public.provinces(id);
alter table public.vehicle_user_roster add column if not exists province_id uuid references public.provinces(id);

-- Join tables receive province_id too, to enable direct RLS and composite tenant checks.
alter table public.plan_personnel add column if not exists province_id uuid references public.provinces(id);
alter table public.personnel_order_personnel add column if not exists province_id uuid references public.provinces(id);
alter table public.project_user_access add column if not exists province_id uuid references public.provinces(id);

-- NOTE: The actual data backfill must be a separate, explicitly reviewed step:
-- UPDATE every table above SET province_id = (SELECT id FROM provinces WHERE province_code='MDH')
-- WHERE province_id IS NULL;
-- Then validate every child row's province_id matches its referenced parent.
-- Only after validation: SET NOT NULL on required tenant tables and add composite
-- unique keys/FKs (province_id,id) to prevent cross-province references.

-- RLS policies are deliberately NOT changed in this draft. Existing policies currently
-- contain broad authenticated SELECT predicates (including fuel, vehicle, roster and
-- vehicle-use tables). Replace/rewrite them only after tenant-aware helper functions
-- and regression tests are authored. Enabling province_id alone does NOT isolate data.

commit;
