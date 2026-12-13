-- Public media cases: documented incidents from news coverage, clearly separate from student reports.
-- They are NOT rows in public.reports (no private data, no case codes, no comments or confirmations).
create table public.media_cases (
  id uuid primary key default gen_random_uuid(),
  category public.report_category not null,
  province_code text check (province_code is null or province_code in ('seoul','busan','incheon','daegu','daejeon','gwangju','ulsan','sejong','gyeonggi','gangwon','chungbuk','chungnam','jeonbuk','jeonnam','gyeongbuk','gyeongnam','jeju')),
  story_text text not null check (char_length(story_text) between 10 and 1500),
  source_name text not null,
  source_url text not null check (source_url ~ '^https://'),
  evidence_label text not null,
  evidence_url text check (evidence_url is null or evidence_url ~ '^https://'),
  case_date date not null,
  date_label text not null,
  created_at timestamptz not null default now()
);
alter table public.media_cases enable row level security;
revoke all on table public.media_cases from public, anon, authenticated, service_role;

-- 1) list: students + media, filter by kind ('all' | 'student' | 'media')
drop function public.list_public_stories(public.report_category, text, int, int, text);
create function public.list_public_stories(_category public.report_category default null, _province text default null, _limit int default 12, _offset int default 0, _sort text default 'latest', _kind text default 'all')
returns table (id uuid, category public.report_category, province_code text, story_text text, approved_month date, confirm_count integer, source_kind text, source_name text, source_url text, evidence_label text, evidence_url text, date_label text)
language sql stable security definer set search_path = '' as $$
  with u as (
    select s.report_id id, r.category, d.province_code, s.story_text, date_trunc('month', coalesce(s.reviewed_at, s.created_at))::date m, s.confirm_count,
           'student'::text k, null::text sn, null::text su, null::text el, null::text eu, null::text dl, coalesce(s.reviewed_at, s.created_at) t
    from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code
    where s.status = 'approved' and _kind in ('all','student')
    union all
    select c.id, c.category, c.province_code, c.story_text, date_trunc('month', c.case_date)::date, 0,
           'media', c.source_name, c.source_url, c.evidence_label, c.evidence_url, c.date_label, c.case_date::timestamptz
    from public.media_cases c where _kind in ('all','media'))
  select id, category, province_code, story_text, m, confirm_count, k, sn, su, el, eu, dl from u
  where (_category is null or category = _category) and (_province is null or province_code = _province)
  order by case when _sort = 'confirmed' then confirm_count end desc nulls last, t desc
  limit least(greatest(coalesce(_limit, 12), 1), 30) offset greatest(coalesce(_offset, 0), 0);
$$;

-- 2) single story / case
drop function public.get_public_story(uuid);
create function public.get_public_story(_id uuid)
returns table (id uuid, category public.report_category, province_code text, story_text text, approved_month date, confirm_count integer, source_kind text, source_name text, source_url text, evidence_label text, evidence_url text, date_label text)
language sql stable security definer set search_path = '' as $$
  select s.report_id, r.category, d.province_code, s.story_text, date_trunc('month', coalesce(s.reviewed_at, s.created_at))::date, s.confirm_count,
         'student'::text, null::text, null::text, null::text, null::text, null::text
  from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code
  where s.report_id = _id and s.status = 'approved'
  union all
  select c.id, c.category, c.province_code, c.story_text, date_trunc('month', c.case_date)::date, 0,
         'media', c.source_name, c.source_url, c.evidence_label, c.evidence_url, c.date_label
  from public.media_cases c where c.id = _id;
$$;

-- 3) map / hero / topic numbers: media counted at province level only (no district), with a kind filter
drop function public.public_map_stats();
create function public.public_map_stats(_kind text default 'all')
returns jsonb language sql stable security definer set search_path = '' as $$
  with a as (
    select d.province_code p, d.name_en dn, r.category::text c, coalesce(s.reviewed_at, s.created_at) t, 'student'::text k
    from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code
    where s.status = 'approved' and _kind in ('all','student')
    union all
    select c.province_code, null, c.category::text, c.case_date::timestamptz, 'media'
    from public.media_cases c where _kind in ('all','media')),
  ap as (select * from a where p is not null)
  select jsonb_build_object(
    'total', (select count(*) from a),
    'media', (select count(*) from a where k = 'media'),
    'pc', coalesce((select jsonb_agg(jsonb_build_array(p, c, n)) from (select p, c, count(*)::int n from ap group by 1,2) x), '[]'::jsonb),
    'dc', coalesce((select jsonb_agg(jsonb_build_array(p, dn, c, n)) from (select p, dn, c, count(*)::int n from a where k = 'student' group by 1,2,3) y), '[]'::jsonb),
    'pm', coalesce((select jsonb_agg(jsonb_build_array(p, m, n)) from (select p, (date_part('year', now())*12+date_part('month', now()) - date_part('year', t)*12 - date_part('month', t))::int m, count(*)::int n from ap where t >= date_trunc('month', now()) - interval '5 months' group by 1,2) z), '[]'::jsonb),
    'latest', (select jsonb_build_object('p', p, 'dn', dn, 'c', c, 't', t, 'k', k) from a order by t desc limit 1));
$$;

-- 4) ledger statistics include media cases
create or replace function public.public_story_stats()
returns jsonb language sql stable security definer set search_path = '' as $$
  with a as (
    select r.category::text c, d.province_code p, 'student'::text k from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code where s.status = 'approved'
    union all select category::text, province_code, 'media' from public.media_cases)
  select jsonb_build_object(
    'total', (select count(*) from a),
    'media', (select count(*) from a where k = 'media'),
    'by_category', coalesce((select jsonb_object_agg(c, n) from (select c, count(*)::int n from a group by 1) x), '{}'::jsonb),
    'by_province', coalesce((select jsonb_object_agg(p, n) from (select p, count(*)::int n from a where p is not null group by 1) y), '{}'::jsonb));
$$;

-- 5) AI: search approved stories and media cases (media marked so the assistant never calls them student reports)
drop function public.ai_search_stories(public.report_category, text, int);
create function public.ai_search_stories(_category public.report_category default null, _province text default null, _limit int default 3)
returns table (id uuid, category public.report_category, province_code text, story_text text, source_kind text, source_name text)
language sql stable security definer set search_path = '' as $$
  with u as (
    select s.report_id id, r.category, d.province_code, left(s.story_text, 600) st, 'student'::text k, null::text sn, coalesce(s.reviewed_at, s.created_at) t
    from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code where s.status = 'approved'
    union all
    select c.id, c.category, c.province_code, left(c.story_text, 600), 'media', c.source_name, c.case_date::timestamptz from public.media_cases c)
  select id, category, province_code, st, k, sn from u
  where (_category is null or category = _category) and (_province is null or province_code = _province)
  order by (k = 'student') desc, t desc
  limit least(greatest(coalesce(_limit, 3), 1), 5);
$$;

revoke all on function public.list_public_stories(public.report_category, text, int, int, text, text), public.get_public_story(uuid), public.public_map_stats(text), public.public_story_stats(), public.ai_search_stories(public.report_category, text, int) from public, anon, authenticated, service_role;
grant execute on function public.list_public_stories(public.report_category, text, int, int, text, text), public.get_public_story(uuid), public.public_map_stats(text), public.public_story_stats() to anon, authenticated;
grant execute on function public.ai_search_stories(public.report_category, text, int) to service_role;
