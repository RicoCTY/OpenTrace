-- Place descriptions travel with the catalog so a post can show a stop summary
-- when the route itself has no written why.

create or replace function public.get_place_catalog()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.slug,
    'nameEn', p.name_en,
    'nameZh', coalesce(p.name_zh, ''),
    'category', p.category,
    'latitude', extensions.st_y(p.geom::extensions.geometry),
    'longitude', extensions.st_x(p.geom::extensions.geometry),
    'photo', p.photo,
    'blurbEn', coalesce(p.blurb_en, ''),
    'blurbZh', coalesce(p.blurb_zh, '')
  ) order by p.name_en), '[]'::jsonb)
  from public.pois p
  where p.retired_at is null and p.slug is not null;
$$;
