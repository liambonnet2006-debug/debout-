# Debout ☀️ — le réveil compétitif

Application iOS native (Swift/SwiftUI) : programme un réveil avec tes amis, et le premier
à accomplir sa mission (pompes, squats, marche, QR code, photo du lit…) gagne la manche.
Chaque joueur a un personnage 3D low-poly dans sa chambre, qui dort, se lève, fait sa
mission et célèbre sa victoire.

- Architecture, limites d'iOS et prérequis Apple : [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)

## Prérequis

- Un Mac avec **Xcode 26** (ou plus récent) et un **iPhone sous iOS 26+**
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) : `brew install xcodegen`
- Un projet [Supabase](https://supabase.com) (gratuit) pour le multijoueur — facultatif en solo

## Installation

### 1. Supabase (multijoueur)

1. Crée un projet sur supabase.com.
2. *SQL Editor* → colle et exécute `supabase/migrations/20261211000000_init.sql`
   (ou `supabase db push` avec la CLI).
3. *Authentication → Providers → Email* : pour un usage entre amis, tu peux désactiver
   « Confirm email » ; sinon chacun confirme son adresse par le lien reçu.
4. *Project Settings → API* : note l'**URL** (`xxxx.supabase.co`) et la clé **anon public**.

### 2. Configuration du projet

```bash
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
# édite Config/Secrets.xcconfig :
#   DEBOUT_BUNDLE_ID  = com.tonnom.debout   (identifiant unique)
#   DEBOUT_TEAM_ID    = ton Team ID (Xcode → Settings → Accounts)
#   SUPABASE_HOST     = xxxx.supabase.co     (sans https://)
#   SUPABASE_ANON_KEY = eyJ...
xcodegen generate
open Debout.xcodeproj
```

`Secrets.xcconfig` est ignoré par git.

### 3. Lancer sur l'iPhone

Branche l'iPhone, choisis-le comme destination, ▶︎. Au premier lancement, autorise
**Alarmes** (indispensable pour un vrai réveil).

### Compte Apple gratuit ?

Le verrouillage d'apps (Family Controls) exige un compte développeur payant. Avec un
compte gratuit :
1. dans `project.yml`, supprime la ligne `- target: DeboutMonitor` des dépendances de `Debout`
   et toute la cible `DeboutMonitor` ;
2. dans `Debout/Debout.entitlements`, supprime la clé `com.apple.developer.family-controls` ;
3. `xcodegen generate`. L'option « Verrouiller des apps » affichera alors qu'elle est indisponible.

## Tests

```bash
# Cœur métier (planification, compteurs, règles, XP, séries…)
cd Packages/DeboutCore && swift test

# Backend : migration + scénario complet à 3 joueurs dans un Postgres jetable
supabase/tests/run.sh        # nécessite PostgreSQL (initdb, pg_ctl, psql)
```

## Utilisation au quotidien

1. **Réveils** → `+` : heure, jours, sonnerie, mission. Pour les missions photo/QR, prépare
   la référence (photo du lit fait, QR imprimé collé dans la cuisine). « Tester la mission »
   permet de vérifier que tout fonctionne avant le lendemain.
2. **Amis** → crée ton compte, partage ton code ami, ajoute celui de tes amis.
3. **Défier** → choisis le mode (First Wins, Même mission, Défi perso), l'heure et les amis.
   Chacun reçoit l'invitation ; en l'acceptant, le réveil se crée sur son téléphone.
4. Le matin : touche **Mission** sur l'alarme (ou ouvre Debout). L'écran de compétition
   montre en direct qui dort, qui est en mission, et le classement.

## Ce qui est vérifié / ce qui ne l'est pas

- ✅ Backend SQL : migration et scénario de bout en bout exécutés sur PostgreSQL 16
  (RLS, amis, invitations, manche, rang atomique, XP, clôture, accès anonyme refusé).
- ✅ `DeboutCore` : suite XCTest écrite (à lancer avec `swift test` sur ton Mac).
- ⚠️ L'app iOS n'a pas encore été compilée : elle a été écrite hors d'un Mac. Les API
  récentes (AlarmKit, RealityKit iOS 18+) peuvent demander de petits ajustements à la
  première compilation dans Xcode.
