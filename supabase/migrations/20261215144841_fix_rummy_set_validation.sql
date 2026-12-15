create or replace function public.rummy_group_is_valid(p_cards jsonb,p_kind text)
returns boolean language plpgsql immutable set search_path=public,pg_temp as $$
declare total integer; jokers integer; nonj integer; c jsonb; rankv integer; ranks integer[]:='{}'; gaps integer:=0; i integer; ace_high boolean:=false;
begin
 total:=jsonb_array_length(coalesce(p_cards,'[]'::jsonb)); if total<3 then return false; end if;
 select count(*) into jokers from jsonb_array_elements(p_cards) x where coalesce((x->>'joker')::boolean,false);
 nonj:=total-jokers; if nonj<1 then return false; end if;
 if p_kind='set' then
  if total>4 then return false; end if;
  if exists(select 1 from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false) group by x->>'suit' having count(*)>1) then return false; end if;
  if (select count(distinct x->>'rank') from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false))<>1 then return false; end if;
  if (select count(distinct x->>'suit') from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false))<>nonj then return false; end if;
  return true;
 elsif p_kind<>'sequence' then return false; end if;
 select count(*) into i from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false) and x->>'rank'='A';
 if i>0 and exists(select 1 from jsonb_array_elements(p_cards) x where x->>'rank' in ('10','J','Q','K')) then ace_high:=true; end if;
 select count(distinct x->>'suit') into i from jsonb_array_elements(p_cards) x where not coalesce((x->>'joker')::boolean,false);
 if i<>1 then return false; end if;
 for c in select value from jsonb_array_elements(p_cards) where not coalesce((value->>'joker')::boolean,false) loop
  rankv:=case c->>'rank' when 'A' then case when ace_high then 14 else 1 end when 'J' then 11 when 'Q' then 12 when 'K' then 13 else (c->>'rank')::int end;
  if rankv=any(ranks) then return false; end if;
  ranks:=array_append(ranks,rankv);
 end loop;
 select array_agg(v order by v) into ranks from unnest(ranks) v;
 if cardinality(ranks)>1 then for i in 2..cardinality(ranks) loop gaps:=gaps+(ranks[i]-ranks[i-1]-1); end loop; end if;
 return gaps<=jokers;
end $$;
