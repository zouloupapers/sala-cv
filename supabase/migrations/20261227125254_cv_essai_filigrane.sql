-- Sala CV : CV d'essai avec filigrane pour les comptes sans formule.
-- data.essai = true : le CV porte le filigrane. Il ne peut être retiré que par unlock_cv(),
-- qui utilise une demande de la formule. Un seul CV d'essai par compte.
create or replace function public.cv_essai_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if coalesce(new.data->>'essai', 'false') = 'true' and exists (
      select 1 from public.cvs c
      where c.user_id = new.user_id and c.id <> new.id and coalesce(c.data->>'essai', 'false') = 'true'
    ) then
      raise exception 'Vous avez déjà un CV d''essai.';
    end if;
    return new;
  end if;
  if coalesce(old.data->>'essai', 'false') = 'true'
     and coalesce(new.data->>'essai', 'false') <> 'true'
     and coalesce(current_setting('salacv.debloque', true), '') <> old.id::text then
    new.data := jsonb_set(coalesce(new.data, '{}'::jsonb), '{essai}', 'true'::jsonb);
  end if;
  return new;
end $$;
revoke execute on function public.cv_essai_guard() from public, anon, authenticated;

drop trigger if exists cvs_essai_guard on public.cvs;
create trigger cvs_essai_guard before insert or update on public.cvs
  for each row execute function public.cv_essai_guard();

-- Débloque un CV d'essai : utilise une demande (Illimité d'abord, puis les packs) et retire le filigrane.
-- Renvoie les demandes restantes (-1 = illimité, -2 = CV déjà débloqué).
create or replace function public.unlock_cv(p_cv_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_left integer;
begin
  if v_uid is null then raise exception 'Non connecté'; end if;
  if not exists (select 1 from public.cvs where id = p_cv_id and user_id = v_uid) then
    raise exception 'CV introuvable';
  end if;
  if not exists (select 1 from public.cvs where id = p_cv_id and user_id = v_uid and coalesce(data->>'essai', 'false') = 'true') then
    return -2;
  end if;
  v_left := public.use_cv_credit();
  perform set_config('salacv.debloque', p_cv_id::text, true);
  update public.cvs set data = jsonb_set(data, '{essai}', 'false'::jsonb) where id = p_cv_id;
  perform set_config('salacv.debloque', '', true);
  return v_left;
end $$;
revoke execute on function public.unlock_cv(uuid) from public, anon;
grant execute on function public.unlock_cv(uuid) to authenticated;
