# Distribuer Debout : installation définitive sur iPhone et invitation des amis

Ce document répond à une question : **comment installer Debout une fois pour toutes, recevoir les mises à jour sans rebrancher l'iPhone au Mac, et faire installer l'app à des amis avec un simple lien ?**

> Les prix et délais Apple ci-dessous correspondent aux conditions publiées au moment de l'écriture (décembre 2026). Vérifie-les sur developer.apple.com au moment de payer.

---

## 1. Comparatif des solutions

| Solution | Coût | Durée de validité | Mises à jour | Amis | Verdict |
|---|---|---|---|---|---|
| Compte Apple **gratuit** (Xcode) | 0 € | **7 jours**, puis l'app ne s'ouvre plus | Rebrancher au Mac | Leur iPhone doit être branché à ton Mac | ❌ Exclu (ta demande) |
| **Ad Hoc** (compte payant) | 99 $/an | 1 an (profil), 100 appareils max | Réinstallation manuelle | Il faut l'identifiant (UDID) de chaque iPhone | ❌ Peu pratique |
| **TestFlight** (compte payant) | 99 $/an | **90 jours par build** | Automatiques via l'app TestFlight | Lien public, jusqu'à 10 000 testeurs | ⚠️ Transition uniquement |
| **App Store, app non répertoriée (Unlisted)** | 99 $/an | **Illimitée** | Automatiques (App Store) | Lien direct App Store, invisible dans la recherche | ✅ **Recommandé** |
| **App Store public** | 99 $/an | **Illimitée** | Automatiques | Recherche + lien | ✅ Aussi possible |

### Recommandation

1. **Adhérer à l'Apple Developer Program** (99 $ par an ; le prix en euros s'affiche au paiement).
2. **Publier d'abord sur TestFlight** (lien public) pour tester avec 2 ou 3 amis pendant quelques jours. Chaque build expire au bout de 90 jours, mais tu en enverras d'autres bien avant.
3. **Publier ensuite sur l'App Store**, soit en **app non répertoriée (Unlisted)**, soit en public. Une fois installée depuis l'App Store :
   - l'app n'expire jamais et survit aux redémarrages ;
   - les mises à jour arrivent automatiquement ;
   - les données (compte Supabase, réveils locaux, références photo et QR) et les autorisations iOS sont conservées d'une version à l'autre, car l'identifiant de l'app ne change pas.

**Unlisted ou public ?** Unlisted cache l'app de la recherche App Store, mais pas des personnes qui ont le lien : c'est l'esprit « entre amis ». Il faut en faire la demande à Apple, avec un formulaire, après une première validation (review). Si la demande traîne, publier en public est sans inconvénient : l'app reste gratuite et sans publicité.

**Ce qui ne change jamais :** l'abonnement Apple Developer doit être renouvelé chaque année. Sinon, l'app disparaît de l'App Store pour les nouveaux téléchargements. Ceux qui l'ont déjà installée la gardent.

---

## 2. Ce que tu dois faire toi-même (dans l'ordre)

### Étape A : Apple Developer Program (≈ 1 à 2 jours)
1. Sur ton iPhone ou ton Mac, vérifie que ton identifiant Apple a la **double authentification** activée.
2. Va sur **developer.apple.com/programs/enroll**, ou utilise l'app **Apple Developer** sur iPhone, qui est plus rapide.
3. Inscris-toi en tant que **particulier** (« Individual »). Ton nom réel apparaîtra comme vendeur sur l'App Store. Pas besoin de numéro D-U-N-S, celui-ci n'est demandé qu'aux entreprises.
4. Paie les 99 $. L'activation prend en général moins de 48 h.
5. Récupère ton **Team ID** : developer.apple.com → Account → Membership details. Mets-le dans `Config/Secrets.xcconfig` (`DEBOUT_TEAM_ID`).

### Étape B : identifiants et capacités (≈ 15 min)
1. Choisis un **identifiant d'app définitif**, par exemple `fr.tonnom.debout`. Il ne pourra plus changer sans perdre les mises à jour. Renseigne-le dans `DEBOUT_BUNDLE_ID`.
2. Dans Xcode → Settings → Accounts, ajoute ton compte. Avec la signature automatique, Xcode crée lui-même :
   - les **App ID** `fr.tonnom.debout` et `fr.tonnom.debout.monitor` ;
   - le **groupe d'apps** `group.fr.tonnom.debout` ;
   - les capacités *App Groups*, *Associated Domains*, *Family Controls* et *Time Sensitive Notifications* ;
   - le certificat **Apple Development** (pour ton iPhone) et le certificat **Apple Distribution** (pour TestFlight et l'App Store) ;
   - les **profils de provisionnement** : un profil de développement et un profil App Store, pour l'app et pour l'extension.
3. **AlarmKit n'exige aucune capacité ni autorisation Apple particulière** : seule la phrase `NSAlarmKitUsageDescription` est nécessaire, et elle est déjà dans le projet. L'utilisateur accepte les alarmes au premier lancement.

### Étape C : autorisation Family Controls (verrouillage d'apps) — à demander tôt
Le verrouillage d'Instagram, TikTok ou YouTube utilise Family Controls. Le droit de **développement** est automatique. En revanche, **distribuer** (TestFlight ou App Store) une app qui l'utilise demande une **autorisation explicite d'Apple** :
1. Connecte-toi en tant que titulaire du compte, puis remplis le formulaire *Family Controls (Distribution) entitlement request* : developer.apple.com/contact/request/family-controls-distribution.
2. Fais **une demande pour chaque identifiant** : `fr.tonnom.debout` **et** `fr.tonnom.debout.monitor`.
3. Usage à décrire : « Autorisation individuelle (`.individual`) : l'utilisateur bloque lui-même certaines apps jusqu'à avoir accompli sa mission de réveil. Aucune donnée d'usage n'est collectée. »
4. Le délai est variable : de quelques jours à plusieurs semaines. **En attendant, publie sans Screen Time** avec la variante de signature `NoScreenTime` :
   - en local : `DEBOUT_SIGNING_VARIANT = NoScreenTime` dans `Config/Secrets.xcconfig` ;
   - sur GitHub (workflow `Release`) : c'est la valeur **par défaut**. Une fois l'accord reçu, crée la variable de dépôt `DEBOUT_SIGNING_VARIANT` = `Full` (*Settings → Secrets and variables → Actions → Variables*).
   - Dans cette variante, les Universal Links restent actifs ; seul le verrouillage d'apps est **masqué** dans l'app (réglages, éditeur de réveil, accueil).
   - Sur **ton** iPhone en développement (Xcode → Run), la variante `Full` fonctionne déjà : le droit de développement est automatique.

### Étape D : domaine des invitations (≈ 30 min)
Les liens `https://<domaine>/invite/CODE` nécessitent un site web qui sert le fichier Apple `apple-app-site-association`. Deux options :

| Option | Coût | Exemple de lien |
|---|---|---|
| Sous-domaine Netlify gratuit | 0 € | `https://debout-tonnom.netlify.app/invite/K7M2P-QX9RT` |
| Domaine personnalisé | ≈ 15 à 25 €/an pour un `.app` | `https://debout.app/invite/K7M2P-QX9RT` |

`debout.app` est un exemple : vérifie qu'il est libre chez un registrar (Gandi, OVH, Cloudflare…), sinon choisis une variante. Les domaines `.app` imposent le HTTPS, que Netlify fournit gratuitement.

1. Crée un compte **Netlify**, puis *Add new site → Import from Git* sur ce dépôt. Le fichier `netlify.toml` configure déjà le build.
2. Dans *Site configuration → Environment variables*, ajoute :
   - `DEBOUT_TEAM_ID`, `DEBOUT_BUNDLE_ID` ;
   - `SUPABASE_HOST` et `SUPABASE_ANON_KEY` (la clé **anon**, jamais `service_role` : le build refuse cette dernière) ;
   - `DEBOUT_CONTACT_EMAIL` (adresse affichée dans la politique de confidentialité) ;
   - plus tard : `DEBOUT_APP_STORE_ID` et/ou `DEBOUT_TESTFLIGHT_URL`.
3. Domaine personnalisé : *Domain management → Add a domain*, puis suis les instructions DNS.
4. Renseigne le domaine, sans `https://`, dans `DEBOUT_INVITE_DOMAIN` (`Config/Secrets.xcconfig`).
5. Vérifie que `https://<domaine>/.well-known/apple-app-site-association` affiche bien un JSON contenant `TEAMID.fr.tonnom.debout`.

> Apple met ce fichier en cache sur son CDN : après une modification, compte jusqu'à 24 h. Sur ton iPhone de test, *Réglages → Développeur → Universal Links → Diagnostics* permet de tester un lien.

### Étape E : Supabase en production (≈ 30 min)
1. Exécute les migrations **dans l'ordre**, avec la CLI (`supabase link --project-ref <ref>` puis `supabase db push`) ou en collant chaque fichier `supabase/migrations/*.sql` dans le SQL Editor :
   - `20261211000000_init.sql`
   - `20261212000000_v2_distribution.sql`
   - `20261213000000_hardening.sql`
2. **E-mails d'inscription.** Le service d'e-mail intégré de Supabase n'écrit qu'aux membres de l'équipe du projet et sa limite est très basse. Deux possibilités :
   - désactiver *Confirm email* (Authentication → Providers → Email), solution simple entre amis ;
   - configurer un SMTP (Resend, Brevo… offres gratuites) dans *Authentication → SMTP Settings*.
3. *Authentication → URL Configuration* : *Site URL* = `https://<domaine>`.
4. **Plan gratuit Supabase** : un projet **inactif pendant 7 jours est mis en pause**. Utilisé chaque matin, il ne le sera pas. Une pause rend le multijoueur indisponible ; les réveils, eux, sonnent toujours. Le plan Pro (25 $/mois) supprime cette limite.
5. Ne colle **jamais** la clé `service_role` dans l'app, le site ou un dépôt. L'app refuse d'ailleurs de démarrer le multijoueur avec une clé secrète.

### Étape F : App Store Connect (≈ 1 h la première fois)
1. **appstoreconnect.apple.com → Apps → +** : nom « Debout – Réveil entre amis », langue principale Français, identifiant = ton bundle ID, SKU libre.
2. Copie l'**Apple ID** numérique de l'app dans `DEBOUT_APP_STORE_ID` (app et Netlify).
3. **Accords** : l'accord « Free Apps » est accepté d'office. Aucune démarche bancaire n'est nécessaire pour une app gratuite.
4. **Statut de commerçant (DSA, obligatoire pour l'Union européenne)** : *Business → Digital Services Act*. Pour une app gratuite, sans revenus et à usage personnel, tu peux te déclarer **non-commerçant** ; ton adresse n'est alors pas publiée.
5. **Confidentialité de l'app**, à faire correspondre avec `PrivacyInfo.xcprivacy` :
   - Coordonnées → *Adresse e-mail* : liée à l'utilisateur, fonctionnalité de l'app, pas de suivi.
   - Identifiants → *Identifiant utilisateur* : idem.
   - Contenu utilisateur → *Contenu de jeu* et *Autre contenu utilisateur* (pseudo, avatar) : idem.
   - Aucune donnée de santé, de localisation, de photo ou de contact. Aucun suivi publicitaire.
   - URL de la politique : `https://<domaine>/privacy`.
6. **Classification par âge** : aucun contenu sensible, donc 4+. Le questionnaire actuel ajoute des questions sur les contenus générés par les utilisateurs : pseudos visibles entre amis seulement.
7. **Chiffrement (export)** : `ITSAppUsesNonExemptEncryption = NO` est déjà dans l'Info.plist. L'app n'utilise que le HTTPS standard, donc aucun document n'est à fournir.
8. **Compte de démonstration pour la review** (obligatoire, car le multijoueur demande un compte) : crée deux comptes de test amis, membres d'un défi. Mets-en un dans *Informations pour la vérification*. Notes prêtes à copier : `fastlane/metadata/review_information/notes.txt`.
9. **Captures d'écran** iPhone 6,9" (1320 × 2868), au moins 3 : accueil, compétition en direct, mission. Prends-les sur ton iPhone ou dans le simulateur.

### Étape G : premier envoi
Depuis Xcode : *Product → Archive → Distribute App → App Store Connect → Upload*.

En automatique, crée une **clé API App Store Connect** (*Users and Access → Integrations → App Store Connect API → Team Keys*). Choisis le rôle **Admin** : c'est nécessaire pour que Xcode crée lui-même le certificat Apple Distribution et les profils sur un Mac sans compte connecté (signature « gérée dans le cloud »). Ensuite :

```bash
bundle install
export ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_KEY_P8_BASE64=$(base64 -i AuthKey_XXXX.p8)
export DEBOUT_TEAM_ID=… DEBOUT_BUNDLE_ID=…
bundle exec fastlane beta      # → TestFlight
bundle exec fastlane release   # → soumission App Store
```

**Avec GitHub (sans Mac allumé)** : dans le dépôt, *Settings → Secrets and variables → Actions → New repository secret*, crée :

| Secret | Valeur |
|---|---|
| `ASC_KEY_ID` | Identifiant de la clé API (10 caractères) |
| `ASC_ISSUER_ID` | *Issuer ID* affiché au-dessus de la liste des clés |
| `ASC_KEY_P8_BASE64` | Contenu de `base64 -i AuthKey_XXXX.p8` |
| `DEBOUT_TEAM_ID`, `DEBOUT_BUNDLE_ID` | Comme dans `Secrets.xcconfig` |
| `SUPABASE_HOST`, `SUPABASE_ANON_KEY` | Clé **anon** uniquement |
| `DEBOUT_INVITE_DOMAIN`, `DEBOUT_APP_STORE_ID` | Comme dans `Secrets.xcconfig` |

Crée aussi l'environnement `production` (*Settings → Environments*) ; tu peux y exiger ta validation manuelle avant chaque envoi. Puis *Actions → Release → Run workflow* (lane `beta`), ou pousse un tag `v1.0.0`. L'.ipa signée est jointe au run (artefact `Debout-ipa`).

Ensuite :
1. **TestFlight** : groupe de testeurs externes → *Enable Public Link*. Ce lien va dans `DEBOUT_TESTFLIGHT_URL` (Netlify) en attendant l'App Store. Le premier build externe passe une courte « Beta App Review ».
2. **App Store** : *Distribution → Prix et disponibilité*, puis soumets à la review (souvent moins de 48 h).
3. **Unlisted** : une fois l'app acceptée, fais la demande sur developer.apple.com/support/unlisted-app (formulaire *Unlisted App Request*) avec l'Apple ID de l'app. Le lien App Store envoyé ensuite par Apple est celui à partager.

---

## 3. Certificats et profils : ce qu'il faut savoir

| Élément | Rôle | Qui le crée | Validité |
|---|---|---|---|
| Certificat **Apple Development** | Installer depuis Xcode sur ton iPhone | Xcode (automatique) | 1 an, renouvelé automatiquement |
| Certificat **Apple Distribution** | Signer les builds TestFlight / App Store | Xcode ou fastlane (automatique, via la clé API) | 1 an. Son expiration **n'affecte pas** les apps déjà installées depuis l'App Store |
| **App ID** (×2 : app + extension) | Identité et capacités | Xcode (automatique) | Permanent |
| **App Group** | Partage de données app ↔ extension | Xcode (automatique) | Permanent |
| Profil **App Store** (×2) | Associe App ID, certificat et entitlements | Xcode ou fastlane (automatique) | 1 an, régénéré au besoin |
| **Clé API App Store Connect** (.p8) | Envoi automatisé (fastlane, CI) | Toi (une fois) | Jusqu'à révocation. **Secret** : ne la committe jamais |

Garde le projet en signature **automatique**, comme dans `project.yml`. Gérer les certificats à la main n'apporte rien ici.

---

## 4. Invitations des amis : le parcours réel

1. Tu crées un défi. Debout génère automatiquement un lien `https://<domaine>/invite/K7M2PQX9RT` :
   - valable 72 h par défaut (configurable de 24 h à 30 jours) ;
   - 10 utilisations maximum par défaut (configurable de 1 à 50) ;
   - une seule utilisation par personne ;
   - révocable à tout moment.
2. Tu l'envoies sur WhatsApp, Instagram, Snapchat, Messenger ou iMessage, via la feuille de partage iOS.
3. **Ton ami a déjà Debout** : iOS ouvre directement l'app (Universal Link), sur l'aperçu du défi → *Rejoindre* ou *Refuser*.
   - Dans les navigateurs intégrés d'Instagram, Snapchat ou Messenger, iOS n'ouvre parfois pas les Universal Links. La page affiche alors un bouton « J'ai déjà Debout : ouvrir le défi » (lien `debout://`).
4. **Ton ami n'a pas Debout** : il arrive sur la page web, qui affiche ton pseudo, le défi, l'heure et la mission, avec un bouton *Installer Debout*.
5. **Après l'installation**, iOS ne permet pas de transmettre automatiquement et de façon fiable un lien à une app fraîchement installée depuis l'App Store (pas de « deferred deep link » sans pistage, interdit par Apple). Le parcours est donc simplifié au maximum :
   - le bouton *Installer* **copie le lien** dans le presse-papiers ;
   - au premier lancement, l'écran d'accueil propose « J'ai reçu un lien d'invitation » → *Coller* (bouton système, sans alerte d'autorisation) ;
   - ou ton ami touche simplement le lien une seconde fois dans la conversation ;
   - dans Safari, la bannière App Store en haut de la page transmet aussi le lien à l'app.
6. L'invitation est conservée pendant la création du compte, même si l'app est fermée entre-temps. Une fois connecté, ton ami rejoint le défi : le réveil se programme sur son iPhone et vous devenez amis automatiquement.

---

## 5. Publier une mise à jour (procédure de routine)

```bash
# 1. Coder, puis vérifier localement
cd Packages/DeboutCore && swift test && cd -
supabase/tests/run.sh
web/tests/run.sh

# 2. Changer la version (Config/Version.xcconfig)
tools/bump_version.sh patch        # 1.0.0 → 1.0.1  (minor / major selon l'ampleur)

# 3. Publier
git commit -am "Version 1.0.1" && git tag v1.0.1 && git push --tags
#   → le workflow GitHub « Release » envoie un build sur TestFlight
#   → GitHub → Actions → Release → Run workflow → lane = release : soumission App Store
#   (sans GitHub : bundle exec fastlane beta / release)
```

Les iPhone se mettent à jour automatiquement depuis l'App Store. Si la mise à jour automatique est désactivée, l'app affiche un bandeau « Debout X.Y est disponible ».

### Faire évoluer la base de données sans casser les anciennes versions
1. Une migration = un nouveau fichier `supabase/migrations/AAAAMMJJHHMMSS_nom.sql`. **Ne modifie jamais** une migration déjà appliquée.
2. Les modifications doivent être **additives** : nouvelles colonnes avec valeur par défaut, nouvelles fonctions. Une fonction utilisée par une ancienne version de l'app garde sa signature. Exemple : `complete_mission(p_round)` appelle `complete_mission_v2`, et `start_round` accepte toujours `p_alarm_at` mais l'ignore.
3. Termine chaque migration par `revoke execute on all functions in schema public from public, anon; grant execute … to authenticated;`, puis ré-applique les exceptions (`get_invite_preview` pour anon).
4. Teste avec `supabase/tests/run.sh` (toutes les migrations sur une base vierge), puis `supabase db push`.
5. Si une ancienne version de l'app ne peut vraiment plus fonctionner, publie d'abord la nouvelle version, attends qu'elle soit disponible, puis augmente `min_supported_version` dans `app_config`. Les anciennes versions affichent alors un écran « Mise à jour nécessaire », et leurs réveils continuent de sonner :

```sql
update public.app_config set latest_version = '1.1.0', min_supported_version = '1.0.0',
  app_store_url = 'https://apps.apple.com/app/id0000000000';
-- Désactiver une fonctionnalité à distance (sans nouvelle version) :
update public.app_config set features = '{"invites": false}';
```

`app_config` ne contient **que des données**. L'app ne télécharge jamais de code (règle App Store 2.5.2) : toute nouvelle fonctionnalité passe par une nouvelle version validée par Apple.
