-- =====================================================================
-- Sala CV : offre Accompagnement (1 500 FCFA / 30 jours), lettres sans CV,
-- suivi des paiements OpenPay et prolongation des abonnements.
-- =====================================================================

-- ---------- Catégorie de formule ----------
-- « cv » : formules qui donnent des demandes de CV (Essentiel, Illimité).
-- « accompagnement » : programme d'accompagnement emploi et stage, sans demande de CV.
alter table public.plans
  add column categorie text not null default 'cv'
  check (categorie in ('cv', 'accompagnement'));

insert into public.plans (id, nom, prix_fcfa, cv_par_periode, lettres, duree_jours, categorie)
values ('accompagnement', 'Accompagnement', 1500, null, false, 30, 'accompagnement')
on conflict (id) do update
  set nom = excluded.nom, prix_fcfa = excluded.prix_fcfa, cv_par_periode = excluded.cv_par_periode,
      lettres = excluded.lettres, duree_jours = excluded.duree_jours, categorie = excluded.categorie, actif = true;

comment on table public.plans is 'Formules Sala CV : Essentiel (1 000 FCFA, 3 CV / 30 jours), Illimité (5 000 FCFA, CV et lettres illimités) et Accompagnement (1 500 FCFA / 30 jours, programme emploi et stage).';

-- ---------- Paiements : dernier message de l'opérateur et date de mise à jour ----------
alter table public.payments add column message text;
alter table public.payments add column updated_at timestamptz not null default now();
create trigger payments_updated_at before update on public.payments for each row execute function public.set_updated_at();
create index payments_status_idx on public.payments (status, created_at) where status = 'pending';

-- ---------- Lettres : une lettre peut exister sans CV (lettre « libre ») ----------
alter table public.letters alter column cv_id drop not null;
drop policy "Créer ses lettres" on public.letters;
create policy "Créer ses lettres" on public.letters
  for insert to authenticated with check (
    (select auth.uid()) = user_id
    and (cv_id is null or exists (select 1 from public.cvs c where c.id = cv_id and c.user_id = (select auth.uid())))
    and (select public.can_write_letters())
  );
drop policy "Modifier ses lettres" on public.letters;
create policy "Modifier ses lettres" on public.letters
  for update to authenticated using ((select auth.uid()) = user_id) with check (
    (select auth.uid()) = user_id
    and (cv_id is null or exists (select 1 from public.cvs c where c.id = cv_id and c.user_id = (select auth.uid())))
  );

-- ---------- Formule CV active : ne tient compte que des formules « cv » ----------
create or replace function public.my_subscription()
returns table (subscription_id uuid, plan_id text, plan_nom text, ends_at timestamptz,
               cv_used integer, cv_limite integer, cv_restants integer, lettres boolean)
language sql stable set search_path = '' as $$
  select s.id, p.id, p.nom, s.ends_at, s.cv_used, p.cv_par_periode,
         case when p.cv_par_periode is null then null else greatest(p.cv_par_periode - s.cv_used, 0) end,
         p.lettres
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = (select auth.uid()) and p.categorie = 'cv' and now() between s.starts_at and s.ends_at
  order by (p.cv_par_periode is null) desc, s.ends_at desc
  limit 1
$$;

-- Tous les abonnements en cours ou à venir de l'utilisateur connecté (pour l'affichage du site)
create or replace function public.my_subscriptions()
returns table (subscription_id uuid, plan_id text, plan_nom text, categorie text, starts_at timestamptz,
               ends_at timestamptz, cv_used integer, cv_limite integer, cv_restants integer, lettres boolean)
language sql stable set search_path = '' as $$
  select s.id, p.id, p.nom, p.categorie, s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode,
         case when p.categorie <> 'cv' then 0
              when p.cv_par_periode is null then null
              else greatest(p.cv_par_periode - s.cv_used, 0) end,
         p.lettres
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = (select auth.uid()) and s.ends_at > now()
  order by s.starts_at
$$;
revoke execute on function public.my_subscriptions() from public, anon;
grant execute on function public.my_subscriptions() to authenticated;

-- Décompte d'une demande de CV : seulement sur une formule « cv »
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
  where s.user_id = v_uid and p.categorie = 'cv' and now() between s.starts_at and s.ends_at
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

-- Lettres de motivation : formule « cv » qui les inclut
create or replace function public.can_write_letters()
returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (
    select 1 from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.user_id = (select auth.uid()) and p.categorie = 'cv' and p.lettres
      and now() between s.starts_at and s.ends_at
  )
$$;

-- Confirmation d'un paiement (serveur uniquement).
-- Formules CV : l'abonnement démarre tout de suite (les demandes s'ajoutent à celles qui restent).
-- Accompagnement : un renouvellement prolonge l'accompagnement en cours, sans perdre de jours.
create or replace function public.confirm_payment(p_payment_id uuid, p_provider_ref text default null, p_raw jsonb default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_pay public.payments%rowtype; v_sub uuid; v_days integer; v_cat text; v_start timestamptz;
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
  select duree_jours, categorie into v_days, v_cat from public.plans where id = v_pay.plan_id;
  v_start := now();
  if v_cat = 'accompagnement' then
    select greatest(now(), coalesce(max(s.ends_at), now())) into v_start
    from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.user_id = v_pay.user_id and p.categorie = 'accompagnement' and s.ends_at > now();
  end if;
  insert into public.subscriptions (user_id, plan_id, payment_id, starts_at, ends_at)
  values (v_pay.user_id, v_pay.plan_id, v_pay.id, v_start, v_start + make_interval(days => v_days))
  returning id into v_sub;
  return v_sub;
end $$;
revoke execute on function public.confirm_payment(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.confirm_payment(uuid, text, jsonb) to service_role;

-- Échec ou annulation d'un paiement (serveur uniquement)
create or replace function public.fail_payment(p_payment_id uuid, p_status text, p_message text default null, p_raw jsonb default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_status not in ('failed', 'cancelled') then raise exception 'Statut invalide'; end if;
  update public.payments
     set status = p_status, message = coalesce(p_message, message), raw = coalesce(p_raw, raw)
   where id = p_payment_id and status = 'pending';
end $$;
revoke execute on function public.fail_payment(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.fail_payment(uuid, text, text, jsonb) to service_role;

-- Un utilisateur ne peut pas avoir plus de 3 paiements en attente en même temps (évite les abus)
create or replace function public.request_payment(p_plan_id text, p_operator text, p_msisdn text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_price integer; v_id uuid; v_pending integer;
begin
  if v_uid is null then raise exception 'Non connecté'; end if;
  select prix_fcfa into v_price from public.plans where id = p_plan_id and actif;
  if v_price is null then raise exception 'Formule inconnue'; end if;
  if p_operator not in ('mtn', 'airtel') then raise exception 'Opérateur inconnu'; end if;
  if p_msisdn !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro Mobile Money invalide'; end if;
  -- les demandes restées sans réponse plus de 30 minutes sont closes
  update public.payments set status = 'cancelled', message = 'Sans réponse après 30 minutes'
   where user_id = v_uid and status = 'pending' and created_at < now() - interval '30 minutes';
  select count(*) into v_pending from public.payments where user_id = v_uid and status = 'pending';
  if v_pending >= 3 then raise exception 'Trop de paiements en attente : validez ou annulez ceux en cours sur votre téléphone.'; end if;
  insert into public.payments (user_id, plan_id, amount_fcfa, operator, msisdn)
  values (v_uid, p_plan_id, v_price, p_operator, p_msisdn)
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.request_payment(text, text, text) from public, anon;
grant execute on function public.request_payment(text, text, text) to authenticated;
