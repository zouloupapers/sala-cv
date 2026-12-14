-- =====================================================================
-- Sala CV (Esika Net) : schéma initial de la base de données Supabase
-- Comptes, CV, lettres de motivation, brouillons, formules, paiements
-- Mobile Money et abonnements. Toutes les tables sont protégées par RLS.
-- =====================================================================

-- ---------- Formules d'abonnement ----------
create table public.plans (
  id             text primary key,
  nom            text not null,
  prix_fcfa      integer not null check (prix_fcfa >= 0),
  cv_par_periode integer check (cv_par_periode is null or cv_par_periode > 0), -- null = illimité
  lettres        boolean not null default false,                               -- lettres de motivation incluses
  duree_jours    integer not null default 30 check (duree_jours > 0),
  actif          boolean not null default true,
  created_at     timestamptz not null default now()
);
comment on table public.plans is 'Formules Sala CV : Essentiel (1 000 FCFA, 3 CV / 30 jours) et Illimité (5 000 FCFA, CV et lettres illimités).';

insert into public.plans (id, nom, prix_fcfa, cv_par_periode, lettres, duree_jours) values
  ('essentiel', 'Essentiel', 1000, 3,    false, 30),
  ('illimite',  'Illimité',  5000, null, true,  30);

-- ---------- Profils (1 par compte Supabase Auth) ----------
create table public.profiles (
  id              uuid primary key references auth.users (id) on delete cascade,
  nom             text not null check (char_length(nom) between 1 and 120),
  telephone       text not null unique check (telephone ~ '^\+[0-9]{8,15}$'),
  consent_version text,
  consent_at      timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
comment on table public.profiles is 'Profil de chaque utilisateur. Créé automatiquement à l''inscription.';

-- ---------- Historique des acceptations des conditions ----------
create table public.consents (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  version     text not null,
  accepted_at timestamptz not null default now()
);
create index consents_user_idx on public.consents (user_id);

-- ---------- CV ----------
create table public.cvs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  profil_type text check (profil_type in ('etudiant','diplome','technicien','commerce','sante','info','admin','enseignement','hotellerie','chauffeur','cadre')),
  titre       text,
  data        jsonb not null default '{}'::jsonb check (pg_column_size(data) <= 1500000),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on column public.cvs.data is 'Contenu complet du CV, au même format que l''objet data du site (identité, profil, expériences, formation, compétences, langues, modèle, couleur…).';
create index cvs_user_updated_idx on public.cvs (user_id, updated_at desc);

-- ---------- Lettres de motivation (formule Illimité) ----------
create table public.letters (
  id         uuid primary key default gen_random_uuid(),
  cv_id      uuid not null references public.cvs (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  entreprise text,
  poste      text,
  source     text check (source in ('annonce','spontanee','reco')),
  data       jsonb not null default '{}'::jsonb,
  texte      text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index letters_user_idx on public.letters (user_id);
create index letters_cv_idx on public.letters (cv_id);

-- ---------- Brouillon du questionnaire (1 par utilisateur) ----------
create table public.drafts (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- ---------- Paiements Mobile Money (via OpenPay) ----------
-- Conservés même après suppression du compte (obligation comptable OHADA) : user_id passe à null.
create table public.payments (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid references public.profiles (id) on delete set null,
  plan_id      text not null references public.plans (id),
  amount_fcfa  integer not null check (amount_fcfa > 0),
  operator     text not null check (operator in ('mtn','airtel')),
  msisdn       text not null,
  status       text not null default 'pending' check (status in ('pending','paid','failed','cancelled')),
  provider     text not null default 'openpay',
  provider_ref text unique,
  raw          jsonb,
  created_at   timestamptz not null default now(),
  paid_at      timestamptz
);
create index payments_user_idx on public.payments (user_id, created_at desc);
create index payments_plan_idx on public.payments (plan_id);

-- ---------- Abonnements ----------
create table public.subscriptions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  plan_id    text not null references public.plans (id),
  payment_id uuid unique references public.payments (id) on delete set null,
  starts_at  timestamptz not null default now(),
  ends_at    timestamptz not null,
  cv_used    integer not null default 0 check (cv_used >= 0),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index subscriptions_user_idx on public.subscriptions (user_id, ends_at desc);
create index subscriptions_plan_idx on public.subscriptions (plan_id);

-- =====================================================================
-- Fonctions et déclencheurs
-- =====================================================================

-- Mise à jour automatique de updated_at
create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();
create trigger cvs_updated_at      before update on public.cvs      for each row execute function public.set_updated_at();
create trigger letters_updated_at  before update on public.letters  for each row execute function public.set_updated_at();
create trigger drafts_updated_at   before update on public.drafts   for each row execute function public.set_updated_at();

-- Création du profil à l'inscription.
-- Le site envoie nom et telephone dans les métadonnées (options.data de signUp).
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, nom, telephone)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'nom'), ''), 'Utilisateur'),
    coalesce(nullif(new.raw_user_meta_data ->> 'telephone', ''), '+' || split_part(new.email, '@', 1))
  );
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Enregistre l'acceptation des conditions d'utilisation et de confidentialité
create or replace function public.accept_terms(p_version text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Non connecté'; end if;
  insert into public.consents (user_id, version) values (v_uid, p_version);
  update public.profiles set consent_version = p_version, consent_at = now() where id = v_uid;
end $$;

-- Abonnement actif de l'utilisateur connecté (cv_restants null = illimité)
create or replace function public.my_subscription()
returns table (subscription_id uuid, plan_id text, plan_nom text, ends_at timestamptz,
               cv_used integer, cv_limite integer, cv_restants integer, lettres boolean)
language sql stable set search_path = '' as $$
  select s.id, p.id, p.nom, s.ends_at, s.cv_used, p.cv_par_periode,
         case when p.cv_par_periode is null then null else greatest(p.cv_par_periode - s.cv_used, 0) end,
         p.lettres
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = (select auth.uid()) and now() between s.starts_at and s.ends_at
  order by (p.cv_par_periode is null) desc, s.ends_at desc
  limit 1
$$;

-- Consomme une demande de CV avant la génération. Renvoie les demandes restantes (-1 = illimité).
-- C'est le serveur qui décompte : le navigateur ne peut pas s'attribuer de crédits.
create or replace function public.use_cv_credit()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_sub uuid; v_used integer; v_limit integer;
begin
  if v_uid is null then raise exception 'Non connecté'; end if;
  select s.id, s.cv_used, p.cv_par_periode into v_sub, v_used, v_limit
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = v_uid and now() between s.starts_at and s.ends_at
    and (p.cv_par_periode is null or s.cv_used < p.cv_par_periode)
  order by (p.cv_par_periode is null) desc, s.ends_at
  limit 1
  for update of s;
  if v_sub is null then
    raise exception 'Aucune demande disponible : choisissez une formule.';
  end if;
  update public.subscriptions set cv_used = cv_used + 1 where id = v_sub;
  if v_limit is null then return -1; end if;
  return v_limit - v_used - 1;
end $$;

-- Vrai si l'utilisateur connecté a une formule qui inclut les lettres de motivation
create or replace function public.can_write_letters()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.user_id = (select auth.uid()) and p.lettres and now() between s.starts_at and s.ends_at
  )
$$;

-- Crée une demande de paiement en attente. Le montant vient de la formule, jamais du navigateur.
create or replace function public.request_payment(p_plan_id text, p_operator text, p_msisdn text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_price integer; v_id uuid;
begin
  if v_uid is null then raise exception 'Non connecté'; end if;
  select prix_fcfa into v_price from public.plans where id = p_plan_id and actif;
  if v_price is null then raise exception 'Formule inconnue'; end if;
  if p_operator not in ('mtn', 'airtel') then raise exception 'Opérateur inconnu'; end if;
  if p_msisdn !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro Mobile Money invalide'; end if;
  insert into public.payments (user_id, plan_id, amount_fcfa, operator, msisdn)
  values (v_uid, p_plan_id, v_price, p_operator, p_msisdn)
  returning id into v_id;
  return v_id;
end $$;

-- Confirme un paiement et active l'abonnement de 30 jours.
-- Réservé au serveur (clé service_role) : à appeler depuis la fonction qui reçoit la confirmation d'OpenPay.
create or replace function public.confirm_payment(p_payment_id uuid, p_provider_ref text default null, p_raw jsonb default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_pay public.payments%rowtype; v_sub uuid; v_days integer;
begin
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;
  if v_pay.user_id is null then raise exception 'Compte supprimé'; end if;
  if v_pay.status = 'paid' then
    select id into v_sub from public.subscriptions where payment_id = v_pay.id;
    return v_sub;
  end if;
  update public.payments
     set status = 'paid', paid_at = now(),
         provider_ref = coalesce(p_provider_ref, provider_ref), raw = coalesce(p_raw, raw)
   where id = v_pay.id;
  select duree_jours into v_days from public.plans where id = v_pay.plan_id;
  insert into public.subscriptions (user_id, plan_id, payment_id, starts_at, ends_at)
  values (v_pay.user_id, v_pay.plan_id, v_pay.id, now(), now() + make_interval(days => v_days))
  returning id into v_sub;
  return v_sub;
end $$;

-- Droits d'exécution
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.accept_terms(text) from public, anon;
revoke execute on function public.my_subscription() from public, anon;
revoke execute on function public.use_cv_credit() from public, anon;
revoke execute on function public.can_write_letters() from public, anon;
revoke execute on function public.request_payment(text, text, text) from public, anon;
revoke execute on function public.confirm_payment(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.accept_terms(text) to authenticated;
grant execute on function public.my_subscription() to authenticated;
grant execute on function public.use_cv_credit() to authenticated;
grant execute on function public.can_write_letters() to authenticated;
grant execute on function public.request_payment(text, text, text) to authenticated;
grant execute on function public.confirm_payment(uuid, text, jsonb) to service_role;

-- =====================================================================
-- Sécurité : Row Level Security
-- =====================================================================
alter table public.plans         enable row level security;
alter table public.profiles      enable row level security;
alter table public.consents      enable row level security;
alter table public.cvs           enable row level security;
alter table public.letters       enable row level security;
alter table public.drafts        enable row level security;
alter table public.payments      enable row level security;
alter table public.subscriptions enable row level security;

-- Formules : visibles par tout le monde (page Tarifs)
create policy "Formules visibles par tous" on public.plans
  for select to anon, authenticated using (actif);

-- Profil : chacun lit son profil et ne peut changer que son nom
create policy "Lire son profil" on public.profiles
  for select to authenticated using ((select auth.uid()) = id);
create policy "Modifier son profil" on public.profiles
  for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
revoke insert, update, delete on public.profiles from anon, authenticated;
grant update (nom) on public.profiles to authenticated;

-- Acceptations : lecture des siennes (l'écriture passe par accept_terms)
create policy "Lire ses acceptations" on public.consents
  for select to authenticated using ((select auth.uid()) = user_id);

-- CV : chacun gère les siens
create policy "Lire ses CV" on public.cvs
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Créer ses CV" on public.cvs
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Modifier ses CV" on public.cvs
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Supprimer ses CV" on public.cvs
  for delete to authenticated using ((select auth.uid()) = user_id);

-- Lettres : uniquement sur ses propres CV, et création réservée à la formule Illimité
create policy "Lire ses lettres" on public.letters
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Créer ses lettres" on public.letters
  for insert to authenticated with check (
    (select auth.uid()) = user_id
    and exists (select 1 from public.cvs c where c.id = cv_id and c.user_id = (select auth.uid()))
    and (select public.can_write_letters())
  );
create policy "Modifier ses lettres" on public.letters
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Supprimer ses lettres" on public.letters
  for delete to authenticated using ((select auth.uid()) = user_id);

-- Brouillon : chacun gère le sien
create policy "Lire son brouillon" on public.drafts
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Créer son brouillon" on public.drafts
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Modifier son brouillon" on public.drafts
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Supprimer son brouillon" on public.drafts
  for delete to authenticated using ((select auth.uid()) = user_id);

-- Paiements et abonnements : lecture seule pour l'utilisateur ; écriture par les fonctions serveur
create policy "Lire ses paiements" on public.payments
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Lire ses abonnements" on public.subscriptions
  for select to authenticated using ((select auth.uid()) = user_id);
revoke insert, update, delete on public.payments, public.subscriptions, public.consents, public.plans from anon, authenticated;

-- =====================================================================
-- Stockage des photos de CV (privé, un dossier par utilisateur)
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', false, 512000, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "Voir ses photos" on storage.objects
  for select to authenticated using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Ajouter ses photos" on storage.objects
  for insert to authenticated with check (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Modifier ses photos" on storage.objects
  for update to authenticated using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Supprimer ses photos" on storage.objects
  for delete to authenticated using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
