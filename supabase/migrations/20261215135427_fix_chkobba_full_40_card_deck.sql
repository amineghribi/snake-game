create or replace function public.chk_make_deck()
returns jsonb language plpgsql volatile as $$
declare d jsonb := '[]'::jsonb; s text; r text; v int; c jsonb;
begin
  foreach s in array array['clubs','diamonds','hearts','spades'] loop
    foreach r in array array['A','2','3','4','5','6','7','J','Q','K'] loop
      v := case r when 'A' then 1 when 'J' then 8 when 'Q' then 9 when 'K' then 10 else r::int end;
      c := jsonb_build_object('id',s||'_'||r,'suit',s,'rank',r,'value',v);
      d := d || jsonb_build_array(c);
    end loop;
  end loop;
  select jsonb_agg(x order by random()) into d from jsonb_array_elements(d) x;
  return d;
end $$;
