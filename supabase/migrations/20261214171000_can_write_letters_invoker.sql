-- can_write_letters n'a pas besoin des droits élevés : la RLS laisse déjà
-- l'utilisateur lire ses abonnements et les formules.
alter function public.can_write_letters() security invoker;
