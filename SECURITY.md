# Audit de sécurité et de confidentialité — Debout v2

Périmètre : app iOS, extension Screen Time, base Supabase (migrations `init`, `v2_distribution`, `hardening`) et site d'invitation.

Légende : ✅ conforme et **vérifié par un test automatisé** · ☑️ conforme par construction, relu mais non testé automatiquement · ⚠️ risque accepté ou limite connue.

## 1. Clés et secrets

| Point | État |
|---|---|
| Seule la clé **anon** (publique) est embarquée dans l'app, via `Secrets.xcconfig` (ignoré par git) → Info.plist | ☑️ |
| L'app **refuse** une clé `service_role` / `sb_secret_` : le multijoueur reste désactivé (`AppConfig.isSecretKey`) | ☑️ (code relu, pas de test iOS) |
| Le build du site **refuse** une clé `service_role` / `sb_secret_` | ✅ (testé : sortie en erreur) |
| Clé API App Store Connect (.p8), certificats : uniquement dans les secrets GitHub ou des variables d'environnement, jamais dans le dépôt | ☑️ |
| La clé anon est visible par quiconque extrait l'app ou lit la page web. C'est normal : elle ne donne que les droits accordés au rôle `anon`, c'est-à-dire **lire `app_config` et appeler `get_invite_preview`**, rien d'autre | ✅ (`hardening_test.sql`) |

## 2. Authentification et sessions

- ☑️ Supabase Auth (e-mail + mot de passe, 8 caractères minimum côté app).
- ☑️ supabase-swift stocke la session (jeton d'accès + jeton de rafraîchissement) dans le **trousseau iOS**. Les jetons d'accès expirent au bout d'une heure et sont renouvelés automatiquement.
- ☑️ La déconnexion révoque la session côté serveur.
- ☑️ **Suppression de compte dans l'app** (exigence App Store 5.1.1(v)) via `delete_my_account()` : effacement en cascade du profil, des amitiés, des résultats, des invitations et des défis créés. Les défis des autres restent intacts.
  - ✅ Testé en SQL (`v2_test.sql`).
- ⚠️ Pas de « Sign in with Apple » : il n'est pas obligatoire, car l'app n'utilise aucun service de connexion tiers (règle 4.8). À ajouter si Google ou une autre connexion tierce l'est un jour.
- ⚠️ Pas de limitation du nombre de tentatives de connexion propre à l'app : on s'appuie sur les limites de Supabase Auth.

## 3. Base de données : Row Level Security

| Contrôle | État |
|---|---|
| RLS activée sur **toutes** les tables | ✅ (`hardening_test.sql`) |
| Aucune table modifiable directement par un client (INSERT/DELETE refusés) ; seuls `username`, `avatar` et `room` du profil sont modifiables | ✅ |
| **XP, rangs, heures de réveil et de fin, vainqueur** : écrits uniquement par des fonctions `security definer`, avec l'horloge du serveur (`now()` / `clock_timestamp()`) | ✅ (`scenario_test.sql`, `v2_test.sql`) |
| Heure de sonnerie d'une manche **calculée par le serveur** à partir de la programmation et du fuseau du défi, heure d'été comprise ; l'heure envoyée par le client est ignorée | ✅ |
| Complétion impossible avant une durée minimale plausible par mission (`implausible_completion`), avec début de mission horodaté par le serveur | ✅ |
| Égalités (même microseconde) → même rang ; verrou de ligne contre les complétions concurrentes | ✅ |
| Lecture : un joueur ne voit que son profil, ceux de ses amis et des membres de ses défis, et ses propres défis, manches et journaux | ✅ (accès croisés testés) |
| L'e-mail n'est jamais exposé aux autres joueurs : il n'est pas dans `profiles`, ni dans l'aperçu public d'invitation | ✅ |
| Fonctions internes (`rank_at`, `scheduled_occurrence`, générateurs de codes, `are_friends`, `log_round_event`…) non appelables via l'API | ✅ |
| Les fonctions créées par de futures migrations ne sont pas exécutables par `anon` par défaut | ✅ |
| ⚠️ `is_member`, `has_friend_link` et `shares_competition` restent appelables par un utilisateur connecté, car les politiques RLS en ont besoin. Elles ne renvoient qu'un booléen sur des UUID aléatoires (impossibles à deviner) | risque accepté |

## 4. Invitations par lien

- ✅ Code de 10 caractères tiré d'un **aléa cryptographique** (`gen_random_bytes`) sur 31 symboles, soit environ 8·10¹⁴ combinaisons ; unicité vérifiée.
- ✅ Expiration (de 1 h à 30 jours), plafond d'utilisations (1 à 50), **une utilisation par personne**, révocation par le créateur (et automatique si le défi est annulé), verrou contre les utilisations concurrentes.
- ✅ Utilisation **idempotente** : rejoindre deux fois ne consomme pas deux utilisations.
- ✅ L'aperçu public (`get_invite_preview`, accessible sans compte) n'expose que le pseudo de l'invitant, le titre, l'heure, le mode, la mission et le nombre de joueurs. Ni e-mail, ni UUID, ni liste de membres.
- ✅ Il faut un compte pour rejoindre ; anon ne peut pas utiliser un lien.
- ✅ Page web : aucun `innerHTML`, tout passe par `textContent`. Un titre piégé (`<img onerror>`) est affiché comme du texte (test Playwright). CSP stricte (`connect-src` limité au serveur Supabase du projet), `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`.
- ✅ L'app n'accepte que les liens de **son** domaine (`https` uniquement) et le schéma `debout://`. Les codes sont validés par leur forme avant tout appel réseau (tests `DeepLinkTests`).
- ⚠️ Le code d'invitation est un secret partagé : quiconque obtient le lien peut rejoindre le défi, dans la limite des utilisations restantes. C'est voulu. En cas de fuite : *Désactiver* le lien.
- ⚠️ Aucune limite de fréquence propre sur `get_invite_preview`. L'énumération est irréaliste (10¹⁴ codes), et les limites de requêtes de Supabase s'appliquent.

## 5. Photos, caméra, capteurs

- ☑️ Les **photos de référence** (lit, objet) et les **secrets des QR codes** sont stockés uniquement sur l'iPhone, dans le conteneur de l'App Group, avec la protection de fichier `completeUntilFirstUserAuthentication`. Ce niveau, plutôt que `complete`, est nécessaire pour qu'une alarme puisse lancer une mission avant le premier déverrouillage. **Aucune photo n'est envoyée au serveur.**
- ☑️ Les images de la caméra (squats, QR, code-barres) sont traitées en mémoire par Vision et AVFoundation, jamais enregistrées.
- ☑️ Les autorisations sont demandées **au moment où elles servent** (caméra à la première mission caméra, mouvements à la première mission de marche ou de secousse), avec des textes d'explication précis dans l'Info.plist.
- ☑️ Screen Time : iOS ne fournit à Debout que des jetons opaques. L'app ne sait pas quelles apps sont bloquées.
- ☑️ La « preuve » envoyée avec une complétion contient uniquement : type de mission, validateur, compteur, durée côté client, version de l'app.

## 6. Réseau et stockage local

- ☑️ HTTPS uniquement (App Transport Security par défaut, aucune exception).
- ☑️ Les données locales (réveils, historique, file d'attente des validations hors ligne) sont en JSON protégé par iOS. Elles ne contiennent ni mot de passe ni jeton (ceux-ci sont dans le trousseau).
- ⚠️ Une validation faite hors ligne est envoyée au retour du réseau. Le serveur retient **son** heure de réception : impossible de « remonter le temps » en coupant le réseau.

## 7. Limites anti-triche assumées (affichées dans l'app)

Aucune validation sur téléphone n'est infalsifiable. L'app affiche, pour chaque mission, sa fiabilité et sa faille connue (`MissionKind.reliability`, `knownLimitation`) :

| Mission | Fiabilité | Faille connue |
|---|---|---|
| QR code, code-barres, calcul, mémoire | Robuste | QR/produit gardé près du lit ; calculs et mémoire faits sans se lever |
| Marche, squats (Vision), photo du lit ou d'un objet | Moyenne | Podomètre secoué ; Vision trompée dans le noir ; photo d'une photo |
| Pompes (capteur de proximité), secousses | Contournable | Main devant l'écran ; secouer depuis le lit |

Le serveur ajoute un contrôle de **durée minimale**, mais il ne peut pas vérifier les capteurs. Une app modifiée (jailbreak) peut appeler l'API directement en respectant ces durées : c'est la limite de tout jeu sans arbitre matériel.

## 8. Exigences de publication Apple couvertes

- ✅ Manifeste de confidentialité `PrivacyInfo.xcprivacy` pour l'app et l'extension : pas de suivi ; données collectées déclarées ; API à « raison requise » déclarée (UserDefaults : `CA92.1`, `1C8F.1`).
- ☑️ `ITSAppUsesNonExemptEncryption = NO`.
- ✅ Politique de confidentialité en français : `/privacy` du site (RGPD, droits, conservation, suppression).
- ☑️ Suppression de compte accessible dans l'app.
- ☑️ Aucun code téléchargé : `app_config` ne contient que des données (règle 2.5.2).
