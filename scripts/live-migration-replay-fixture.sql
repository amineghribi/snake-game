-- Disposable PostgreSQL 17 bootstrap for replaying the exact SQL stored in the live Supabase ledger.
-- This is used only by GitHub Actions; it does not connect to any hosted Supabase project.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

-- The first Chkobba migration publishes public.chk_rooms to this publication.
create publication supabase_realtime;
