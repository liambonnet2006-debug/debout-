# Ce qui a été testé, et ce qui reste à tester sur un vrai iPhone

**Contexte honnête :** le développement a eu lieu dans un conteneur Linux, sans Mac et sans iPhone. L'app iOS est **compilée** à chaque push sur un Mac GitHub (Xcode 26, SDK iOS 26.5), mais elle n'a **jamais été exécutée** : ni sur simulateur, ni sur iPhone. Tout ce qui se passe à l'exécution (AlarmKit, RealityKit, caméra, capteurs, liens, signature) reste à tester.

## ✅ Réellement exécuté (et reproductible)

| Commande | Ce qu'elle vérifie | Résultat |
|---|---|---|
| `cd Packages/DeboutCore && swift test` | 54 tests XCTest du cœur métier (Swift 6.2.3, Linux) | ✅ 54/54 |
| `supabase/tests/run.sh` | Toutes les migrations sur PostgreSQL 16 vierge + 3 scénarios | ✅ tous passés |
| `web/tests/run.sh` | Site d'invitation construit, servi, ouvert dans Chromium (iPhone 15 émulé), avec la **vraie fonction SQL** derrière | ✅ 11/11 |
| CI GitHub `macos-26` : `xcodebuild build` (Debug, simulateur) | Compilation complète de l'app + extension + Supabase : types, API AlarmKit / RealityKit / FamilyControls / AppIntents | ✅ sans erreur ni avertissement dans le code de Debout |
| CI GitHub `macos-26` : `xcodebuild archive` (Release, `generic/platform=iOS`, arm64) | Archive pour iPhone réel, **non signée** ; Info.plist (AlarmKit, schéma `debout`, version), extension `DeboutMonitor.appex`, `PrivacyInfo.xcprivacy`, résolution des 3 variantes d'entitlements | ✅ |

Les tests ont été validés par sabotage : une assertion volontairement fausse fait bien échouer la suite.

### Détail : cœur métier (`DeboutCore`)
- **Liens** : analyse des Universal Links `https://<domaine>/invite/CODE`, `www.`, paramètre `?code=`, liens ami ; rejet des domaines étrangers, de `http`, des sous-domaines piégés et des codes invalides ou injectés ; schéma `debout://` ; texte collé contenant un lien noyé dans un message.
- **Versions** : comparaison, politique de mise à jour (`à jour` / `recommandée` / `obligatoire` / `en avance`), décodage du JSON réel de `app_config`, interrupteurs de fonctionnalités.
- **Missions** : chaque mission a une description et, si sa validation n'est pas robuste, une faille documentée ; préréglages de difficulté ; durées minimales **identiques** au serveur ; nouveaux types décodables ; jeu de mémoire (déterminisme, erreur = recommencer, séquence qui s'allonge, fin).
- **Compétition** : rangs ex aequo (1, 1, 3), abandon classé en dernier et considéré comme final, détection « hors ligne ».
- **Alarmes** : passage à l'heure d'été (Paris, 29/03/2026), conversion d'un défi vers un autre fuseau (jour de la semaine décalé), bascule en dates fixes quand les changements d'heure diffèrent (Paris / New York, mars), réveil de compétition interprété dans le fuseau du défi, identifiants système dérivés, compatibilité des anciennes données, plan de synchronisation différentiel (rien ne bouge si rien n'a changé, remplacement, suppression, reprogrammation si l'alarme a disparu du système, nettoyage des orphelines).
- Tests de la v1 : planification, compteurs de répétitions, validation impossible avant la cible, XP, niveaux, séries, classement, codes ami…

### Détail : base de données
- **Scénario v1 (3 joueurs)** : amis, défi, invitations, manche, rang atomique, XP, clôture, refus d'accès anonyme ; mission terminée trop vite → `implausible_completion`.
- **v2** :
  - configuration distante lisible sans compte mais non modifiable ;
  - heure d'été et jours de la semaine ;
  - invitations : format, aperçu anonyme sans e-mail, utilisation idempotente, amitié créée, compteur, `invite_already_used`, `invite_exhausted`, `invite_revoked`, `invite_expired`, révocation réservée au créateur ;
  - manches : heure client ignorée, abandon, égalité, preuve, clôture automatique, journal d'événements, classement (abandon = manche jouée, pas une victoire) ;
  - annulation : réservée au créateur, liens révoqués, `competition_inactive` ;
  - suppression de compte en cascade.
- **Durcissement** :
  - fonctions internes inaccessibles à `anon` et `authenticated` ;
  - RLS sur toutes les tables, aucune écriture directe, XP non modifiable ;
  - privilèges par défaut des futures fonctions.

### Détail : site d'invitation
- Lien valide : pseudo de l'invitant, titre, heure et jours, mission, nombre de joueurs ; bouton `debout://invite/CODE` ; lien App Store ; bannière Safari avec `app-argument`.
- « Installer » copie le lien dans le presse-papiers.
- Lien révoqué ou inexistant : message clair, boutons masqués. Ce test a révélé un bug réel (CSS) qui a été corrigé.
- Chemin malveillant rejeté sans appel serveur ; titre piégé (XSS) affiché comme du texte.
- Lien ami ; serveur injoignable → le lien reste utilisable.
- `apple-app-site-association` : JSON valide, `Content-Type: application/json`, pas de redirection.
- Politique de confidentialité ; aucune erreur JavaScript, CSP comprise.

## ❌ Non testé : à faire sur ton Mac et ton iPhone

### 1. Signature (avant tout le reste)
La compilation et l'archive sont vérifiées, mais **pas la signature** : elle demande ton compte Apple. Premier test : Xcode → *Run* sur ton iPhone (variante `Full`), puis le workflow `Release` (variante `NoScreenTime`) vers TestFlight.

### 2. Alarmes (le plus important)
| # | Scénario | Attendu |
|---|---|---|
| A1 | Premier lancement → « Autoriser les alarmes » | Fenêtre système AlarmKit ; Réglages → « Réveil système fiable » |
| A2 | Réveil dans 2 min, **app tuée** (balayée), iPhone **verrouillé** et en **silencieux** | L'alarme sonne plein écran avec la sonnerie choisie |
| A3 | Idem en **Concentration** (Sommeil) | Sonne |
| A4 | Bouton **Mission** sur l'alarme | L'app s'ouvre sur la mission (ou sur la compétition) |
| A5 | Bouton **Arrêter** | La sonnerie s'arrête ; en ouvrant Debout dans les 90 min, la mission est proposée |
| A6 | Réveil récurrent lun-ven : vérifier deux jours de suite | Sonne chaque jour |
| A7 | **Redémarrer l'iPhone** la veille | L'alarme sonne quand même, même sans déverrouillage |
| A8 | Changer de fuseau (Réglages → Général → Date et heure) avec un défi d'un autre fuseau | L'heure locale affichée et l'alarme suivent le fuseau du défi |
| A9 | Modifier un réveil pendant qu'un autre **sonne** | Celui qui sonne n'est pas coupé |
| A10 | Refuser AlarmKit | « Mode dégradé » affiché ; notifications reçues (pas en silencieux) |
| A11 | Les 4 sonneries | Audibles, durée acceptable |
| A12 | Mise à jour de l'app (TestFlight → nouvelle build) | Réveils toujours programmés, données conservées |

### 3. Missions
- **Pompes** : téléphone au sol, 10 pompes → compte juste ? Les faux positifs (main) sont connus.
- **Squats** de face, en éclairage du matin.
- **Marche** de 500 pas.
- **Secousses**.
- **Calcul** et **Mémoire** : les trois niveaux.
- **Photo du lit** : référence le soir, validation le matin, et vérifier qu'un lit **défait** est refusé ; régler le curseur si besoin.
- **Photo d'un objet**, **QR code imprimé** (le QR d'un autre doit être refusé).
- **Code-barres** de produits courants (EAN-13).
- **Mission de secours** : une mission photo imposée sans référence sur le téléphone.

### 4. Compétition (au moins 2 iPhone)
- Création d'un défi, puis lien partagé par WhatsApp et iMessage.
- Ami **avec** l'app : le lien ouvre l'app sur l'aperçu → Rejoindre → réveil créé.
- Ami **sans** l'app :
  - page web, puis TestFlight ou App Store ;
  - premier lancement → « J'ai reçu un lien » → Coller → création de compte → défi rejoint.
- Lien ouvert depuis **Instagram, Snapchat et Messenger** (navigateurs intégrés) : bouton « ouvrir le défi ».
- Le matin : classement en direct, progression, « hors ligne » (couper le Wi-Fi et les données d'un joueur pendant 2 min), victoire, ex aequo improbable, abandon, défaite.
- Validation **en mode avion** puis retour du réseau : envoi automatique, avec l'heure de réception du serveur.
- Annulation du défi par le créateur : le réveil disparaît chez l'autre au lancement suivant.
- Historique : journal horodaté d'une manche.
- Universal Links : *Réglages → Développeur → Universal Links → Diagnostics* avec le lien réel.

### 5. Comptes et publication
- Inscription, connexion, déconnexion, **suppression de compte**.
- Écran « Mise à jour nécessaire » : `update app_config set min_supported_version = '9.0.0'`, puis remettre la valeur.
- Screen Time : choix des apps, blocage au réveil, déblocage après la mission et après le délai maximum. Nécessite l'autorisation Family Controls d'Apple pour TestFlight et l'App Store.
- 3D : fluidité de la chambre et des animations, y compris les nouvelles missions.
- Accessibilité : VoiceOver sur l'écran de mission, taille de texte maximale.
