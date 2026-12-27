-- Sala CV : liste des entreprises de l'Accompagnement emploi et stage.
-- Lisible seulement par les comptes qui ont un Accompagnement en cours.
create table if not exists public.entreprises (
  id integer primary key,
  nom text not null,
  secteur text,
  ville text,
  email_rh text,
  email_non_officiel boolean not null default false,
  autre_email text,
  telephone text,
  site text,
  site_note text,
  recrutement text,
  filieres text[] not null default '{}',
  metiers text,
  repere text,
  anciennete text,
  verifiee boolean not null default false,
  updated_at timestamptz not null default now()
);
comment on table public.entreprises is 'Entreprises du Congo-Brazzaville proposées dans l''Accompagnement (où postuler selon la filière). Contacts publiés par les entreprises ou des annuaires ; email_non_officiel = adresse à vérifier.';

alter table public.entreprises enable row level security;

create or replace function public.has_accompagnement()
returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (
    select 1 from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.user_id = (select auth.uid()) and p.categorie = 'accompagnement'
      and public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
  )
$$;
revoke execute on function public.has_accompagnement() from public, anon;
grant execute on function public.has_accompagnement() to authenticated;

drop policy if exists "Lecture avec un accompagnement en cours" on public.entreprises;
create policy "Lecture avec un accompagnement en cours" on public.entreprises
  for select to authenticated using ((select public.has_accompagnement()));

revoke all on public.entreprises from anon;
grant select on public.entreprises to authenticated;

-- Les données (127 entreprises) sont chargées à part, depuis le tableau « Entreprises » :
-- elles ne sont pas dans ce dépôt public, pour que la liste reste réservée aux abonnés.
