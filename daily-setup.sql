-- Daily preparation uses saved progress only. No credentials or private data leave the database.
create or replace function public.comp_daily_brief(p jsonb, target date)
returns jsonb language plpgsql stable set search_path='' as $$
declare r record; budget integer:=0; used integer:=0; chosen jsonb:='[]'; backlog jsonb:='[]'; m integer;
begin
 select coalesce(round((d->>'h')::numeric*60),0)::integer into budget
 from jsonb_array_elements(coalesce(p->'plan','[]')) w,
 jsonb_array_elements(w->'days') d where d->>'isoDate'=target::text limit 1;
 budget:=coalesce(budget,0);
 for r in
 select d->>'isoDate' as due,t,ord from jsonb_array_elements(coalesce(p->'plan','[]')) w,
 jsonb_array_elements(w->'days') d,
 jsonb_array_elements(d->'tasks') with ordinality as ts(t,ord)
 where d->>'isoDate'<=target::text and t->>3 is not null
 and (not coalesce((t->>2)::boolean,false) or d->>'isoDate'=target::text or t->>4=target::text)
 order by d->>'isoDate',ord
 loop
  m:=greatest(0,coalesce((r.t->>0)::integer,0));
  if (budget>0 and used+m<=budget) or coalesce((r.t->>2)::boolean,false) then
   chosen:=chosen||jsonb_build_array(r.t->>3); used:=used+m;
  else backlog:=backlog||jsonb_build_array(r.t->>3); end if;
 end loop;
 return jsonb_build_object('date',target::text,'generatedAt',to_char(now() at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),'budget',budget,'minutes',used,'entries',chosen,'backlog',backlog);
end $$;
revoke all on function public.comp_daily_brief(jsonb,date) from public,anon,authenticated;

create or replace function public.refresh_comp_daily()
returns integer language plpgsql security definer set search_path='' as $$
declare n integer; target date:=(now() at time zone 'America/St_Vincent')::date;
begin
 update public.planners set data=jsonb_set(data,'{dailyBrief}',public.comp_daily_brief(data,target)),updated_at=now()
 where data->>'dailyAuto'='true' and coalesce(data->'dailyBrief'->>'date','')<target::text;
 get diagnostics n=row_count; return n;
end $$;
revoke all on function public.refresh_comp_daily() from public,anon,authenticated;

create extension if not exists pg_cron with schema pg_catalog;
-- St. Vincent stays at UTC-4. 06:00 UTC is 02:00 local.
select cron.schedule('comp-together-daily-2am','0 6 * * *','select public.refresh_comp_daily();');
