-- Disposable PostgreSQL fixture matching the live columns/constraints used by Blockblock.
-- This file is only for the CI postgres service; it never targets Supabase production.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

create schema private;

create table public.chk_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  status text not null default 'waiting'
    check (status = any (array['waiting'::text,'playing'::text,'finished'::text])),
  public_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  game_type text not null default 'chkobba'
    check (game_type = any (array['chkobba'::text,'rummy'::text,'chess'::text,'domino'::text,'kharbga'::text])),
  max_players smallint not null default 2 check (max_players between 2 and 4)
);
create table public.chk_players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chk_rooms(id) on delete cascade,
  token text not null unique,
  name text not null,
  seat integer not null,
  created_at timestamptz not null default now(),
  unique (room_id, seat)
);
alter table public.chk_rooms enable row level security;
alter table public.chk_players enable row level security;
