create or replace function public.jsonb_set(target jsonb, path text, value jsonb)
returns jsonb language sql immutable as $$
  select pg_catalog.jsonb_set(target, array[path], value, true);
$$;
