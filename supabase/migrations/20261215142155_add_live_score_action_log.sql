create or replace function public.chk_append_score_log()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  entries jsonb;
  action_text text;
begin
  action_text := new.public_state->>'last_action';
  if action_text is not null
     and action_text is distinct from (old.public_state->>'last_action') then
    entries := coalesce(new.public_state->'score_log','[]'::jsonb);
    entries := entries || jsonb_build_array(jsonb_build_object(
      'action', action_text,
      'scores', coalesce(new.public_state->'scores','[0,0]'::jsonb),
      'turn', new.public_state->'turn',
      'at', now()
    ));
    if jsonb_array_length(entries) > 60 then
      entries := (select coalesce(jsonb_agg(value order by ord),'[]'::jsonb)
                  from jsonb_array_elements(entries) with ordinality e(value,ord)
                  where ord > jsonb_array_length(entries)-60);
    end if;
    new.public_state := jsonb_set(new.public_state,'{score_log}',entries,true);
  end if;
  return new;
end;
$$;
drop trigger if exists chk_rooms_score_log on public.chk_rooms;
create trigger chk_rooms_score_log
before update of public_state on public.chk_rooms
for each row execute function public.chk_append_score_log();
