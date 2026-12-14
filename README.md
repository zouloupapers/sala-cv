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
- Abonnements en FCFA : Essentiel 1 000 FCFA (3 CV / 30 jours), Illimité 5 000 FCFA (CV et lettres illimités)
- Pages Conditions d'utilisation, Politique de confidentialité et Politique cookies
- Animations, désactivées automatiquement si l'appareil demande moins d'animations

## État actuel : prototype

- Les comptes, CV et lettres sont enregistrés dans le navigateur (localStorage), pas sur un serveur.
- Le paiement MTN MoMo / Airtel Money est simulé : aucun argent n'est débité.
- La rédaction se fait avec des modèles par métier, sans IA en ligne dans cette version.

## Ouvrir le site

Tout le site tient dans un seul fichier : `index.html`. Le logo (le S de Sala tracé d'un seul trait) est aussi disponible seul dans `logo.svg`. L'image d'aperçu du lien (`og-image.png`, 1200 × 630) et les icônes (`favicon-32.png`, `apple-touch-icon.png`) s'affichent quand on partage le lien du site, par exemple sur WhatsApp ou Facebook. Une fois le site en ligne sous son propre nom de domaine, remplacez l'adresse de `og:image` dans `index.html` par celle du site. Ouvrez-le dans un navigateur, ou activez GitHub Pages (Settings > Pages > branche `main`, dossier `/`).

## Prochaines étapes

- Base de données et comptes en ligne (Supabase)
- Paiement Mobile Money réel (OpenPay)
- Rédaction par IA via une API côté serveur
- Compléter le RCCM et l'adresse du siège dans les conditions d'utilisation, et faire relire les pages légales par un juriste

© 2026 Esika Net. Tous droits réservés.
