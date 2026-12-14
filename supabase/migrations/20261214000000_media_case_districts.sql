-- Media cases can name a district; the map then counts them in district tiles.
alter table public.media_cases add column if not exists district_name text;

update public.media_cases set district_name = 'Gwanak-gu'    where province_code = 'seoul' and story_text like 'Foreign students at Seoul National University%';
update public.media_cases set district_name = 'Mapo-gu'      where province_code = 'seoul' and story_text like 'A US citizen told a Korean newspaper she was refused entry to a bar in Hongdae%';
update public.media_cases set district_name = 'Yongsan-gu'   where province_code = 'seoul' and story_text like 'An Indian student in Korea told local media he was refused entry to a club in Itaewon%';
update public.media_cases set district_name = 'Seongbuk-gu'  where province_code = 'seoul' and story_text like 'Chinese students at Korea University%';
update public.media_cases set district_name = 'Seongdong-gu' where province_code = 'seoul' and story_text like 'A cafe in Seongsu-dong%';
update public.media_cases set district_name = 'Dongjak-gu'   where province_code = 'seoul' and story_text like 'A Soongsil University dormitory notice%';
update public.media_cases set district_name = 'Suwon'        where province_code = 'gyeonggi' and story_text like 'A man was sentenced to one year in jail by the Suwon District Court%';

create or replace function public.public_map_stats(_kind text default 'all')
returns jsonb language sql stable security definer set search_path = '' as $$
  with a as (
    select d.province_code p, d.name_en dn, r.category::text c, coalesce(s.reviewed_at, s.created_at) t, 'student'::text k
    from public.public_stories s join public.reports r on r.id = s.report_id join public.districts d on d.code = r.district_code
    where s.status = 'approved' and _kind in ('all','student')
    union all
    select c.province_code, c.district_name, c.category::text, c.case_date::timestamptz, 'media'
    from public.media_cases c where _kind in ('all','media')),
  ap as (select * from a where p is not null)
  select jsonb_build_object(
    'total', (select count(*) from a),
    'media', (select count(*) from a where k = 'media'),
    'pc', coalesce((select jsonb_agg(jsonb_build_array(p, c, n)) from (select p, c, count(*)::int n from ap group by 1,2) x), '[]'::jsonb),
    'dc', coalesce((select jsonb_agg(jsonb_build_array(p, dn, c, n)) from (select p, dn, c, count(*)::int n from a where dn is not null group by 1,2,3) y), '[]'::jsonb),
    'pm', coalesce((select jsonb_agg(jsonb_build_array(p, m, n)) from (select p, (date_part('year', now())*12+date_part('month', now()) - date_part('year', t)*12 - date_part('month', t))::int m, count(*)::int n from ap where t >= date_trunc('month', now()) - interval '5 months' group by 1,2) z), '[]'::jsonb),
    'latest', (select jsonb_build_object('p', p, 'dn', dn, 'c', c, 't', t, 'k', k) from a order by t desc limit 1));
$$;
