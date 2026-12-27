# Senga CV

Anciennement « Sala CV » (renommé le 27 décembre 2026). Les identifiants techniques invisibles gardent l'ancien nom pour ne pas casser les comptes : clés du navigateur `salacv-*`, adresses techniques `@telephone.salacv.app`, dépôt GitHub et projet Supabase `sala-cv`.

Site de création de CV et de lettres de motivation pour le Congo-Brazzaville. Un produit **Esika Net**.

L'utilisateur choisit son métier, répond à quatre étapes de questions (identité et photo, formation, expériences, compétences), et le site rédige un CV adapté à son profil, qu'il peut modifier puis télécharger en PDF.

## Fonctionnalités

- Acceptation des conditions d'utilisation et de la politique de confidentialité à la première visite
- Compte en ligne par numéro de téléphone et mot de passe : l'utilisateur retrouve ses CV sur n'importe quel téléphone
- Questionnaire en 4 étapes, 11 profils de métier, photo, compétences proposées selon le diplôme
- Rédaction du CV selon le profil : ordre des rubriques, résumé, missions, compétences, modèle et couleur
- Éditeur avec 3 modèles (Moderne, Classique, Épuré), 6 couleurs, aperçu A4 sur plusieurs pages
- Rubriques Projets réalisés (nom, lien, description) et GitHub / LinkedIn dans l'éditeur ; les liens sont cliquables dans le PDF
- Lettre de motivation rédigée à partir du CV (formule Illimité)
- Export PDF et copie du texte
- Analyse de CV gratuite : l'utilisateur dépose son CV (PDF, Word .docx ou texte collé) ou choisit un de ses CV Senga CV, et reçoit une note sur 10, ses points forts, ses défauts, les améliorations prioritaires et un bilan par rubrique
- Formules en FCFA : Essentiel 1 000 FCFA, un pack de 3 CV sans limite de durée (quand les 3 CV sont faits, on reprend un pack ; plusieurs packs s'additionnent) ; Illimité 5 000 FCFA pour 30 jours (CV et lettres illimités)
- Questionnaire : le dernier diplôme, puis autant d'autres formations que nécessaire (bouton « Ajouter une formation », 5 au plus) ; dans le CV, le dernier diplôme vient en premier, les autres du plus récent au plus ancien
- Menu : un bouton « Accompagnement » avec les jours restants apparaît en haut tant que l'Accompagnement est actif, et mène à « Mon accompagnement »
- CV d'essai gratuit : sans formule, on peut générer un CV d'essai, avec le filigrane « CV d'essai – Senga CV » sur l'aperçu et le PDF, et la copie du texte bloquée. Un seul par compte. Le bouton « Débloquer » utilise une demande de la formule (ou mène au paiement, puis débloque le CV tout de suite) et retire le filigrane
- Accompagnement emploi et stage : 1 500 FCFA / 30 jours. Page « Mon accompagnement » : la personne indique son domaine d'études et le poste souhaité (facultatif), le site propose les entreprises du Congo-Brazzaville où postuler (127 entreprises, 22 filières) avec leurs contacts, les compétences à mettre en avant, puis l'analyse de son CV avec les compétences attendues trouvées ou manquantes. Se cumule avec une formule CV ; un nouveau paiement prolonge la période en cours
- Paiement MTN MoMo et Airtel Money par OpenPay, confirmé côté serveur
- Pages Conditions d'utilisation, Politique de confidentialité et Politique cookies
- Animations, désactivées automatiquement si l'appareil demande moins d'animations

## État actuel

- Les comptes, CV, lettres, brouillons et abonnements sont enregistrés dans Supabase. Le navigateur garde une copie pour un affichage rapide ; chaque modification est envoyée au serveur moins d'une seconde après.
- La photo est réduite dans le navigateur et enregistrée dans le CV.
- Le paiement passe par les fonctions serveur `paiement` et `openpay-callback`. Tant que la clé OpenPay n'est pas ajoutée, le site affiche « Le paiement Mobile Money en ligne ouvre très bientôt » avec un lien WhatsApp vers Esika Net, et aucun argent n'est débité.
- Ouvert dans l'aperçu Claude ou avec `?demo` dans l'adresse, le site reste en version de démonstration (tout dans le navigateur, paiement simulé).
- La rédaction se fait avec des modèles par métier, sans IA en ligne dans cette version.
- L'analyse de CV se fait dans le navigateur avec des règles (rubriques, coordonnées, dates, chiffres, longueur, informations personnelles à retirer). Les CV scannés (images) ne peuvent pas être analysés sans IA : l'utilisateur colle alors le texte.

## Ouvrir le site

Tout le site tient dans un seul fichier : `index.html`. Le logo (le S de Senga tracé d’un seul trait) est aussi disponible seul dans `logo.svg`. L'image d'aperçu du lien (`og-image.png`, 1200 × 630) et les icônes (`favicon-32.png`, `apple-touch-icon.png`) s'affichent quand on partage le lien du site, par exemple sur WhatsApp ou Facebook. Une fois le site en ligne sous son propre nom de domaine, remplacez l'adresse de `og:image` dans `index.html` par celle du site. Adresse principale : https://sengacv.netlify.app/ (Netlify, relié à ce dépôt : chaque envoi sur `main` met le site à jour). Copie sur GitHub Pages : https://zouloupapers.github.io/sala-cv/ ; la balise `canonical` indique à Google que l'adresse Netlify est la principale. `robots.txt` et `sitemap.xml` sont pour Google Search Console. Avec un nom de domaine, remplacez l'adresse dans `canonical`, `og:url`, `og:image`, `twitter:image`, les données JSON-LD, `robots.txt` et `sitemap.xml`.

## Base de données (Supabase)

Projet Supabase **sala-cv** (région Paris, eu-west-3), adresse de l'API : `https://oeijyozxayffcjzguhgt.supabase.co`. Le schéma est dans `supabase/migrations/`.

| Table | Contenu |
|---|---|
| `plans` | Formules CV : Essentiel (1 000 FCFA, pack de 3 CV, `duree_jours` vide = sans limite de durée), Illimité (5 000 FCFA / 30 jours) ; formule `accompagnement` (1 500 FCFA / 30 jours, catégorie `accompagnement`) |
| `profiles` | Un profil par compte : nom, téléphone (+242…), version des conditions acceptée |
| `consents` | Historique des acceptations des conditions |
| `cvs` | Les CV (contenu complet en JSON, même format que le site). `data.essai = true` : CV d'essai avec filigrane ; un déclencheur empêche de retirer le filigrane sans passer par `unlock_cv()` et refuse un 2e CV d'essai |
| `entreprises` | Les 127 entreprises de l'Accompagnement (filières, contacts, page recrutement). Lisible seulement avec un Accompagnement en cours (RLS, fonction `has_accompagnement()`) |
| `letters` | Les lettres de motivation, liées à un CV ou sans CV |
| `drafts` | Le questionnaire en cours de chaque utilisateur |
| `payments` | Paiements Mobile Money (MTN, Airtel) via OpenPay, conservés 10 ans |
| `subscriptions` | Abonnements et packs, avec le nombre de CV utilisés ; `ends_at` vide pour un pack, terminé quand ses CV sont utilisés |

Fonctions appelables par le site (`supabase.rpc(...)`) :

- `accept_terms(version)` : enregistre l'acceptation des conditions
- `my_subscription()` : formule CV active et demandes restantes
- `my_subscriptions()` : toutes les formules actives (CV et accompagnement), plus le dernier pack terminé (`actif = false`)
- `use_cv_credit()` : décompte une demande avant de générer un CV (refuse s'il n'en reste plus)
- `unlock_cv(id_cv)` : débloque un CV d'essai en utilisant une demande de la formule (refuse s'il n'en reste plus) et retire le filigrane
- `can_write_letters()` : vrai si la formule inclut les lettres
- `request_payment(formule, opérateur, numéro)` : crée un paiement en attente ; le montant vient de la base, pas du navigateur ; 3 paiements en attente au plus, annulés après 30 minutes
- `confirm_payment(id_paiement)` et `fail_payment(...)` : réservées au serveur (clé service_role) ; la confirmation active l'abonnement, ou prolonge l'accompagnement en cours

Sécurité : RLS activée sur toutes les tables. Chacun ne voit que ses données ; personne ne peut s'ajouter un abonnement ou des crédits depuis le navigateur ; les lettres ne peuvent être créées qu'avec la formule Illimité. Un stockage privé `photos` (un dossier par utilisateur, 500 Ko max) est prêt si l'on veut plus tard sortir les photos des CV.

Connexion : par numéro de téléphone et mot de passe, sans SMS. L'inscription passe par la fonction serveur `compte`, qui crée le compte Supabase Auth avec une adresse technique dérivée du numéro (`242XXXXXXXXX@telephone.salacv.app`), déjà confirmée : aucun e-mail n'est envoyé et le réglage « Confirm email » n'a pas besoin d'être changé. Le profil se crée automatiquement. Comme il n'y a pas de vraie adresse e-mail, un mot de passe oublié se réinitialise par le support (WhatsApp) dans Authentication > Users.

Le projet gratuit de Supabase se met en pause après environ une semaine sans visite. Il faut alors le relancer depuis le tableau de bord (Restore project), ou passer à l'offre payante quand le site a des clients.

## Fonctions serveur (Supabase Edge Functions)

Le code est dans `supabase/functions/`. Les trois fonctions sont déployées.

| Fonction | Rôle |
|---|---|
| `compte` | Crée un compte (nom, téléphone, mot de passe) ; refuse un numéro déjà inscrit |
| `paiement` | `start` : crée le paiement en base puis demande le paiement à OpenPay ; `status` : donne l'état du paiement et revérifie chez OpenPay s'il est encore en attente |
| `openpay-callback` | Reçoit l'avis de paiement d'OpenPay, revérifie toujours l'état auprès d'OpenPay avec la clé secrète, puis active l'abonnement. Un montant différent du prix reste en attente pour vérification |

## Brancher OpenPay

1. Créer le compte marchand sur openpay.cg et récupérer la clé API.
2. Dans Supabase : Edge Functions > Secrets, ajouter `OPENPAY_API_KEY` avec cette clé. Facultatif : dans OpenPay, onglet Callback, activer la signature et copier le secret dans `OPENPAY_SIGNING_SECRET`.
3. Dans OpenPay, renseigner l'URL de callback : `https://oeijyozxayffcjzguhgt.supabase.co/functions/v1/openpay-callback`
4. Faire un vrai paiement de 1 000 FCFA avec son propre compte et vérifier dans la table `payments` que le statut passe à `paid`.

Les clés ne vont jamais dans `index.html` : elles restent dans les secrets Supabase. Un paiement peut aussi se valider à la main dans l'éditeur SQL : `select public.confirm_payment('<id du paiement>');`

## Prochaines étapes

- Ajouter la clé OpenPay et faire le premier vrai paiement
- Acheter un nom de domaine (par exemple sengacv.cg ou sengacv.com) et le relier à Netlify
- Rédaction par IA via une API côté serveur
- Compléter le RCCM et l'adresse du siège dans les conditions d'utilisation, et faire relire les pages légales par un juriste

© 2026 Esika Net. Tous droits réservés.
