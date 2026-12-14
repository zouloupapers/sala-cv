# Sala CV

Site de création de CV et de lettres de motivation pour le Congo-Brazzaville. Un produit **Esika Net**.

L'utilisateur choisit son métier, répond à quatre étapes de questions (identité et photo, formation, expériences, compétences), et le site rédige un CV adapté à son profil, qu'il peut modifier puis télécharger en PDF.

## Fonctionnalités

- Acceptation des conditions d'utilisation et de la politique de confidentialité à la première visite
- Compte par numéro de téléphone et mot de passe
- Questionnaire en 4 étapes, 11 profils de métier, photo, compétences proposées selon le diplôme
- Rédaction du CV selon le profil : ordre des rubriques, résumé, missions, compétences, modèle et couleur
- Éditeur avec 3 modèles (Moderne, Classique, Épuré), 6 couleurs, aperçu A4 sur plusieurs pages
- Lettre de motivation rédigée à partir du CV (formule Illimité)
- Export PDF et copie du texte
- Analyse de CV gratuite : l'utilisateur dépose son CV (PDF, Word .docx ou texte collé) ou choisit un de ses CV Sala CV, et reçoit une note sur 10, ses points forts, ses défauts, les améliorations prioritaires et un bilan par rubrique
- Abonnements en FCFA : Essentiel 1 000 FCFA (3 CV / 30 jours), Illimité 5 000 FCFA (CV et lettres illimités)
- Pages Conditions d'utilisation, Politique de confidentialité et Politique cookies
- Animations, désactivées automatiquement si l'appareil demande moins d'animations

## État actuel : prototype

- Les comptes, CV et lettres sont enregistrés dans le navigateur (localStorage), pas sur un serveur.
- Le paiement MTN MoMo / Airtel Money est simulé : aucun argent n'est débité.
- La rédaction se fait avec des modèles par métier, sans IA en ligne dans cette version.
- L'analyse de CV se fait dans le navigateur avec des règles (rubriques, coordonnées, dates, chiffres, longueur, informations personnelles à retirer). Les CV scannés (images) ne peuvent pas être analysés sans IA : l'utilisateur colle alors le texte.

## Ouvrir le site

Tout le site tient dans un seul fichier : `index.html`. Le logo (le S de Sala tracé d'un seul trait) est aussi disponible seul dans `logo.svg`. L'image d'aperçu du lien (`og-image.png`, 1200 × 630) et les icônes (`favicon-32.png`, `apple-touch-icon.png`) s'affichent quand on partage le lien du site, par exemple sur WhatsApp ou Facebook. Une fois le site en ligne sous son propre nom de domaine, remplacez l'adresse de `og:image` dans `index.html` par celle du site. Ouvrez-le dans un navigateur, ou activez GitHub Pages (Settings > Pages > branche `main`, dossier `/`).

## Base de données (Supabase)

Projet Supabase **sala-cv** (région Paris, eu-west-3), adresse de l'API : `https://oeijyozxayffcjzguhgt.supabase.co`. Le schéma est dans `supabase/migrations/`.

| Table | Contenu |
|---|---|
| `plans` | Formules : Essentiel (1 000 FCFA, 3 CV / 30 jours) et Illimité (5 000 FCFA, CV et lettres illimités) |
| `profiles` | Un profil par compte : nom, téléphone (+242…), version des conditions acceptée |
| `consents` | Historique des acceptations des conditions |
| `cvs` | Les CV (contenu complet en JSON, même format que le site) |
| `letters` | Les lettres de motivation, liées à un CV |
| `drafts` | Le questionnaire en cours de chaque utilisateur |
| `payments` | Paiements Mobile Money (MTN, Airtel) via OpenPay, conservés 10 ans |
| `subscriptions` | Abonnements de 30 jours et nombre de CV utilisés |

Fonctions appelables par le site (`supabase.rpc(...)`) :

- `accept_terms(version)` : enregistre l'acceptation des conditions
- `my_subscription()` : formule active et demandes restantes
- `use_cv_credit()` : décompte une demande avant de générer un CV (refuse s'il n'en reste plus)
- `can_write_letters()` : vrai si la formule inclut les lettres
- `request_payment(formule, opérateur, numéro)` : crée un paiement en attente ; le montant vient de la base, pas du navigateur
- `confirm_payment(id_paiement)` : réservée au serveur (clé service_role), active l'abonnement quand OpenPay confirme

Sécurité : RLS activée sur toutes les tables. Chacun ne voit que ses données ; personne ne peut s'ajouter un abonnement ou des crédits depuis le navigateur ; les lettres ne peuvent être créées qu'avec la formule Illimité. Les photos vont dans le stockage privé `photos`, un dossier par utilisateur (`<id_utilisateur>/photo.jpg`, 500 Ko max).

Connexion : par numéro de téléphone et mot de passe, sans SMS. Le site crée le compte Supabase Auth avec une adresse technique dérivée du numéro (`242XXXXXXXXX@telephone.salacv.app`) et envoie `nom` et `telephone` dans les métadonnées ; le profil se crée automatiquement. Dans Supabase, la confirmation d'adresse e-mail doit être désactivée (Authentication > Sign In / Providers > Email > Confirm email). Comme il n'y a pas de vraie adresse e-mail, un mot de passe oublié se réinitialise par le support (WhatsApp).

Tant qu'OpenPay n'est pas branché, un paiement de test se valide à la main dans l'éditeur SQL : `select public.confirm_payment('<id du paiement>');`

## Prochaines étapes

- Brancher le site sur la base Supabase (comptes, CV, abonnements)
- Paiement Mobile Money réel (OpenPay)
- Rédaction par IA via une API côté serveur
- Compléter le RCCM et l'adresse du siège dans les conditions d'utilisation, et faire relire les pages légales par un juriste

© 2026 Esika Net. Tous droits réservés.
