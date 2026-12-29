create or replace function public.case_breakdown(dimension text)
returns table (key text, total bigint, active bigint, disposed bigint, next_hearing date)
language sql stable security invoker set search_path = public
as $$
  select
    case dimension
      when 'advocate' then advocate
      when 'client' then client_name
      when 'court' then court
      when 'type' then case_type
      when 'priority' then priority
      else status
    end as key,
    count(*) as total,
    count(*) filter (where status not in ('disposed','closed')) as active,
    count(*) filter (where status in ('disposed','closed')) as disposed,
    min(next_hearing_date) filter (where next_hearing_date >= current_date) as next_hearing
  from public.cases
  group by 1
  order by 2 desc, 1
$$;
revoke execute on function public.case_breakdown(text) from public, anon;
grant execute on function public.case_breakdown(text) to authenticated, service_role;