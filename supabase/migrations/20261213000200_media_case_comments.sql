-- Comments on public-media cases. A comment now belongs to exactly one target: an approved student story (story_id)
-- or a media case (media_id). Function signatures are unchanged, so the story-comments edge function needs no change.
alter table public.story_comments alter column story_id drop not null;
alter table public.story_comments add column media_id uuid references public.media_cases(id) on delete cascade;
alter table public.story_comments add constraint story_comments_one_target check ((story_id is null) <> (media_id is null));
create index story_comments_media_idx on public.story_comments (media_id, created_at);

create or replace function public.list_story_comments(_story uuid)
returns table (id uuid, parent_id uuid, depth smallint, nick text, body text, created_at timestamptz, mine boolean, status text, report_count integer)
language sql stable security definer set search_path = '' as $$
  select c.id, c.parent_id, c.depth,
         'Student ' || upper(substr(md5(c.author_id::text || coalesce(c.story_id, c.media_id)::text), 1, 4)),
         case when c.status = 'hidden' then '' else c.body end,
         c.created_at,
         coalesce(c.author_id = (select auth.uid()), false),
         c.status,
         case when (public.has_role('moderator') or public.has_role('admin')) then c.report_count else 0 end
  from public.story_comments c
  where coalesce(c.story_id, c.media_id) = _story
    and (exists (select 1 from public.public_stories s where s.report_id = _story and s.status = 'approved')
         or exists (select 1 from public.media_cases m where m.id = _story))
    and (c.status = 'visible' or public.has_role('moderator') or public.has_role('admin'))
  order by c.created_at
  limit 300;
$$;

create or replace function public.add_story_comment(_story uuid, _parent uuid, _author uuid, _body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d smallint := 0; pid uuid; nid uuid; sid uuid; mid uuid;
begin
  if exists (select 1 from public.public_stories where report_id = _story and status = 'approved') then sid := _story;
  elsif exists (select 1 from public.media_cases where id = _story) then mid := _story;
  else raise exception 'not_found' using errcode = 'P0002'; end if;
  if _parent is not null then
    select id, depth + 1 into pid, d from public.story_comments where id = _parent and coalesce(story_id, media_id) = _story and status = 'visible';
    if pid is null then raise exception 'not_found' using errcode = 'P0002'; end if;
    if d > 3 then d := 3; pid := (select parent_id from public.story_comments where id = _parent); end if;
  end if;
  insert into public.story_comments (story_id, media_id, parent_id, depth, author_id, body)
  values (sid, mid, case when _parent is null then null else coalesce(pid, _parent) end, d, _author, _body) returning id into nid;
  return nid;
end $$;

revoke all on function public.list_story_comments(uuid), public.add_story_comment(uuid, uuid, uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.list_story_comments(uuid) to anon, authenticated;
grant execute on function public.add_story_comment(uuid, uuid, uuid, text) to service_role;
