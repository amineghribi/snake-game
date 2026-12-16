create or replace function public.rummy_validate_hand(p_hand jsonb,p_groups jsonb)
returns boolean language plpgsql immutable set search_path=public,pg_temp as $$
declare grp jsonb; ids jsonb; group_cards jsonb; seen text[]:='{}'; total integer:=0;
 sequences integer:=0; pure_sequences integer:=0; card_id text; kind text;
begin
 if jsonb_array_length(coalesce(p_hand,'[]'::jsonb))<>13 then return false; end if;
 if jsonb_typeof(coalesce(p_groups,'null'::jsonb))<>'array' then return false; end if;
 for grp in select value from jsonb_array_elements(p_groups) loop
  kind:=grp->>'type'; ids:=grp->'cards';
  if jsonb_typeof(ids)<>'array' or jsonb_array_length(ids)<3 then return false; end if;
  select coalesce(jsonb_agg(h.value order by g.ord),'[]'::jsonb) into group_cards
  from jsonb_array_elements(ids) with ordinality g(id,ord)
  join jsonb_array_elements(p_hand) h(value) on h.value->>'id'=g.id#>>'{}';
  if jsonb_array_length(group_cards)<>jsonb_array_length(ids) then return false; end if;
  for card_id in select value#>>'{}' from jsonb_array_elements(ids) loop
   if card_id=any(seen) then return false; end if;
   seen:=array_append(seen,card_id); total:=total+1;
  end loop;
  if not public.rummy_group_is_valid(group_cards,kind) then return false; end if;
  if kind='sequence' then
   sequences:=sequences+1;
   if not exists(select 1 from jsonb_array_elements(group_cards) c where coalesce((c->>'joker')::boolean,false)) then pure_sequences:=pure_sequences+1; end if;
  end if;
 end loop;
 if total<>13 or cardinality(seen)<>13 then return false; end if;
 if exists(select 1 from jsonb_array_elements(p_hand) h where not (h->>'id'=any(seen))) then return false; end if;
 return sequences>=2 and pure_sequences>=1;
end $$;
