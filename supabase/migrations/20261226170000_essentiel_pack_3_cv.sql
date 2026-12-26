-- =====================================================================
-- Sala CV : la formule Essentiel devient un pack de 3 CV sans limite de durée.
-- Le pack reste valable jusqu'à ce que les 3 CV soient générés ; il faut ensuite
-- en reprendre un. Illimité (5 000 FCFA) et Accompagnement (1 500 FCFA) restent
-- des formules de 30 jours.
-- =====================================================================

-- duree_jours null = pas de limite de durée (pack) ; ends_at null = abonnement sans date de fin
alter table public.plans alter column duree_jours drop not null;
alter table public.plans alter column duree_jours drop default;
alter table public.subscriptions alter column ends_at drop not null;

update public.plans set duree_jours = null where id = 'essentiel';

comment on column public.plans.duree_jours is 'Durée en jours ; null = pack sans limite de durée, valable jusqu''à épuisement des CV.';
comment on column public.subscriptions.ends_at is 'Fin de l''abonnement ; null = pack sans date de fin, terminé quand tous ses CV sont utilisés.';
comment on table public.plans is 'Formules Sala CV : Essentiel (1 000 FCFA, pack de 3 CV sans limite de durée), Illimité (5 000 FCFA / 30 jours, CV et lettres illimités) et Accompagnement (1 500 FCFA / 30 jours, programme emploi et stage).';

-- Un abonnement est en cours s'il a commencé et :
--   - avec une date de fin : tant que cette date n'est pas passée ;
--   - sans date de fin (pack) : tant qu'il lui reste des CV.
create or replace function public.subscription_is_active(p_starts timestamptz, p_ends timestamptz, p_used integer, p_limit integer)
returns boolean language sql stable set search_path = '' as $$
  select p_starts <= now()
     and case when p_ends is null then (p_limit is null or p_used < p_limit)
              else now() < p_ends end
$$;

-- Formule CV active (la plus avantageuse en premier)
create or replace function public.my_subscription()
returns table (subscription_id uuid, plan_id text, plan_nom text, ends_at timestamptz,
               cv_used integer, cv_limite integer, cv_restants integer, lettres boolean)
language sql stable set search_path = '' as $$
  select s.id, p.id, p.nom, s.ends_at, s.cv_used, p.cv_par_periode,
         case when p.cv_par_periode is null then null else greatest(p.cv_par_periode - s.cv_used, 0) end,
         p.lettres
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = (select auth.uid()) and p.categorie = 'cv'
    and public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
  order by (p.cv_par_periode is null) desc, s.ends_at desc nulls last
  limit 1
$$;

-- Tous les abonnements en cours de l'utilisateur connecté, plus le nombre de packs terminés
-- (pour que le site sache dire « vos 3 CV sont utilisés »).
drop function if exists public.my_subscriptions();
create function public.my_subscriptions()
returns table (subscription_id uuid, plan_id text, plan_nom text, categorie text, starts_at timestamptz,
               ends_at timestamptz, cv_used integer, cv_limite integer, cv_restants integer, lettres boolean,
               actif boolean)
language sql stable set search_path = '' as $$
  select s.id, p.id, p.nom, p.categorie, s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode,
         case when p.categorie <> 'cv' then 0
              when p.cv_par_periode is null then null
              else greatest(p.cv_par_periode - s.cv_used, 0) end,
         p.lettres,
         public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.user_id = (select auth.uid())
    and (public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
         -- le dernier pack terminé reste visible, marqué actif = false
         or s.id = (select s2.id from public.subscriptions s2 join public.plans p2 on p2.id = s2.plan_id
                    where s2.user_id = (select auth.uid()) and s2.ends_at is null
                    order by s2.created_at desc limit 1))
  order by s.starts_at
$$;
revoke execute on function public.my_subscriptions() from public, anon;
grant execute on function public.my_subscriptions() to authenticated;

-- Décompte d'une demande de CV : Illimité d'abord, puis les formules qui expirent, puis les packs (le plus ancien d'abord)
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
  where s.user_id = v_uid and p.categorie = 'cv'
    and public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
    and (p.cv_par_periode is null or s.cv_used < p.cv_par_periode)
  order by (p.cv_par_periode is null) desc, s.ends_at nulls last, s.starts_at
  limit 1
  for update of s;
  if v_sub is null then
    raise exception 'Aucune demande disponible : choisissez une formule.';
  end if;
  update public.subscriptions set cv_used = cv_used + 1 where id = v_sub;
  if v_limit is null then return -1; end if;
  return v_limit - v_used - 1;
end $$;

-- Lettres de motivation : formule « cv » en cours qui les inclut (Illimité)
create or replace function public.can_write_letters()
returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (
    select 1 from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.user_id = (select auth.uid()) and p.categorie = 'cv' and p.lettres
      and public.subscription_is_active(s.starts_at, s.ends_at, s.cv_used, p.cv_par_periode)
  )
$$;

-- Confirmation d'un paiement (serveur uniquement) : un pack n'a pas de date de fin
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
  values (v_pay.user_id, v_pay.plan_id, v_pay.id, v_start,
          case when v_days is null then null else v_start + make_interval(days => v_days) end)
  returning id into v_sub;
  return v_sub;
end $$;
revoke execute on function public.confirm_payment(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.confirm_payment(uuid, text, jsonb) to service_role;
