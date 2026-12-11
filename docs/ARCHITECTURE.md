# Debout — Architecture technique

## 1. Vue d'ensemble

```
┌──────────────────────────── iPhone (iOS 26+) ─────────────────────────────┐
│                                                                           │
│  SwiftUI (Features/*)  ──►  AppModel (orchestration, @Observable)         │
│        │                        │                                         │
│        │      ┌─────────────────┼──────────────────┬──────────────────┐   │
│        ▼      ▼                 ▼                  ▼                  ▼   │
│  Scene3D    AlarmService    Validateurs        BackendService   AppLockService
│  RealityKit AlarmKit +      CoreMotion,        supabase-swift   FamilyControls
│  low-poly   notifications   Vision, AVFound.   (Auth, RPC,      ManagedSettings
│             de repli        proximité          Realtime)        DeviceActivity
│        │                        │                  │                  │   │
│        └──────────────► DeboutCore (Swift pur, testé) ◄──────────────┘   │
│                         règles, calculs, compteurs, stats                 │
│                                                                           │
│  LocalStore / ReferenceStore : JSON + photos dans l'App Group,            │
│  protection de fichier iOS ; session Supabase dans le Trousseau.          │
│                                                                           │
│  Extension DeboutMonitor (DeviceActivityMonitor) : pose/retire le         │
│  bouclier Screen Time à l'heure du réveil, même app fermée.               │
└───────────────────────────────────────────┬───────────────────────────────┘
                                            │ HTTPS + WebSocket
┌───────────────────────────────────────────▼───────────────────────────────┐
│ Supabase : Postgres + RLS + fonctions RPC security definer + Realtime     │
│ profiles · friendships · competitions · competition_members ·             │
│ rounds · round_results                                                    │
└───────────────────────────────────────────────────────────────────────────┘
```

### Principes

- **Logique métier isolée** dans le package `DeboutCore` (aucune dépendance Apple UI) :
  planification, compteurs de répétitions, règles de compétition, XP/niveaux/séries,
  codes amis. Testé par `swift test`.
- **Le serveur fait autorité** pour la compétition : le rang, le vainqueur et l'XP sont
  attribués par `complete_mission()` avec l'horloge du serveur et un verrou sur la manche.
  Un téléphone à l'heure trafiquée ne peut pas gagner.
- **Tables en lecture seule** pour les clients (RLS) ; toute écriture passe par une RPC
  qui vérifie les règles (amis uniquement, membre accepté, fenêtre horaire…).
- **Validation honnête** : `MissionProgress.isValidated` ne peut devenir vrai que via
  `markValidated(by:)` appelé par un validateur matériel, et seulement si la cible est atteinte.
- **Mode solo sans serveur** : les réveils et missions fonctionnent hors ligne ; le
  multijoueur s'active quand Supabase est configuré et l'utilisateur connecté.

### Arborescence

```
Debout/
├── project.yml                 # XcodeGen (génère Debout.xcodeproj)
├── Config/                     # xcconfig (bundle id, équipe, clés Supabase)
├── Packages/DeboutCore/        # cœur métier + tests unitaires
├── Debout/                     # app iOS
│   ├── App/                    # point d'entrée, AppModel, navigation
│   ├── DesignSystem/           # couleurs, typographie, composants
│   ├── Persistence/            # stockage local chiffré par iOS
│   ├── Services/
│   │   ├── Alarm/              # AlarmKit + repli notifications + intent
│   │   ├── Backend/            # Supabase (DTO + service)
│   │   ├── Missions/           # caméra, Vision, CoreMotion, proximité
│   │   └── ScreenTime/         # verrouillage d'apps
│   ├── Scene3D/                # RealityKit : maillages low-poly, perso, chambre
│   ├── Features/               # écrans SwiftUI
│   └── Resources/              # icône, sonneries
├── DeboutMonitor/              # extension DeviceActivityMonitor
├── supabase/migrations/        # schéma SQL
└── supabase/tests/             # tests SQL de bout en bout (Postgres local)
```

## 2. Technologies

| Besoin | Choix | Pourquoi |
|---|---|---|
| UI | SwiftUI (iOS 26) | natif, animations fluides, `@Observable` |
| Réveil | **AlarmKit** (iOS 26) | seule API qui donne à une app tierce de vraies alarmes |
| Repli réveil | UserNotifications | si AlarmKit est refusé (mode dégradé, signalé à l'écran) |
| 3D | **RealityKit** (`ARView` en mode non-AR) | SceneKit est déprécié depuis iOS 26 |
| Missions | CoreMotion, capteur de proximité, AVFoundation, Vision | validation par capteurs réels |
| Pas | **CoreMotion (CMPedometer)** plutôt que HealthKit | HealthKit reçoit les pas par lots, avec plusieurs minutes de retard |
| Backend | Supabase (Auth, Postgres, RLS, RPC, Realtime) | temps réel + sécurité au niveau des lignes |
| Verrouillage d'apps | FamilyControls + ManagedSettings + DeviceActivity | seule méthode autorisée par Apple |
| Projet | XcodeGen | projet reproductible, pas de `.pbxproj` à la main |

## 3. Limitations d'iOS (à connaître)

1. **Réveil fiable = iOS 26 + AlarmKit.** Avec l'autorisation « Alarmes », Debout sonne
   comme l'app Horloge : app fermée, mode silencieux, Concentration.
   Sans elle, Debout se rabat sur des notifications, qui **ne sonnent pas en mode
   silencieux** et dont le son est limité à 30 s. L'app affiche alors « Mode dégradé ».
   Les « alertes critiques » (qui ignorent le silencieux) exigent un entitlement qu'Apple
   n'accorde pas aux réveils.
2. **Le bouton « Arrêter » de l'alarme système ne peut pas être retiré.** Une app ne peut
   pas forcer l'utilisateur à faire sa mission pour couper le son. La compétition se gagne
   en validant la mission dans Debout ; le verrouillage d'apps reste actif tant qu'elle
   n'est pas faite.
3. **Pas d'exécution en arrière-plan à l'heure du réveil.** L'app ne « tourne » pas la nuit.
   Le bouton « Mission » de l'alarme ouvre l'app ; sinon, à l'ouverture, Debout détecte
   un réveil sonné depuis moins de 90 min dont la mission n'est pas faite.
4. **Screen Time** : verrouillage réel des apps possible, mais
   - Debout ne connaît pas le nom des apps (jetons opaques choisis par l'utilisateur) ;
   - l'utilisateur peut toujours révoquer l'autorisation dans Réglages ;
   - un intervalle `DeviceActivity` ne traverse pas minuit et dure au moins 15 min ;
   - le bouclier tombe automatiquement à la fin de la fenêtre (2 h par défaut).
5. **Validation des missions** :
   - *pompes* : capteur de proximité (visage qui s'approche de l'écran posé au sol) ;
     fiable pour compter, mais on peut tricher avec la main — limite assumée ;
   - *squats* : posture du corps par Vision ; demande un bon éclairage et le corps entier ;
   - *lit / objet* : comparaison d'empreinte visuelle avec **ta** photo de référence.
     Vision ne sait pas si un lit est « fait » : il vérifie que la scène ressemble à la
     référence. Le seuil est réglable ;
   - *QR code* : secret aléatoire propre au téléphone, imprimé et collé dans une autre pièce ;
   - *pas* : podomètre matériel, uniquement les pas depuis le début de la mission.
6. **Missions imposées par un ami** (modes Même mission / Défi perso) qui demandent une
   référence (photo, QR) : chaque joueur utilise sa propre référence ; s'il n'en a pas,
   Debout bascule visiblement sur une mission de secours vérifiable (5 calculs difficiles).
7. **Fuseaux horaires** : une compétition est réglée à une heure locale identique pour tous
   (amis dans le même fuseau). Le serveur enregistre le fuseau du créateur.
8. **Temps réel** : nécessite une connexion. En cas d'échec, la mission compte en solo et
   un sondage toutes les 5 s complète le WebSocket.

## 4. Compte Apple Developer et autorisations

| Fonction | Compte gratuit (Personal Team) | Compte payant (99 €/an) | Remarque |
|---|---|---|---|
| Installer sur ton iPhone | ✅ (réinstaller tous les 7 jours) | ✅ (1 an) | |
| AlarmKit (vraies alarmes) | ✅ | ✅ | autorisation demandée à l'utilisateur, pas d'entitlement |
| Caméra, mouvement, proximité, Vision | ✅ | ✅ | autorisations utilisateur |
| App Group (partage app ↔ extension) | ✅ | ✅ | |
| Notifications « Time Sensitive » | ✅ | ✅ | capacité Xcode |
| **Family Controls (verrouillage d'apps)** | ❌ | ✅ en développement | **TestFlight / App Store : demande d'entitlement à Apple** (formulaire « Family Controls Distribution ») |
| Sign in with Apple (non utilisé au MVP) | ❌ | ✅ | |
| TestFlight pour tes amis | ❌ | ✅ | nécessaire pour qu'ils installent l'app |

> Avec un compte gratuit : supprime la cible `DeboutMonitor` et la clé
> `com.apple.developer.family-controls` des entitlements (voir README) ; tout le reste fonctionne.

Pour **défier tes amis**, ils doivent avoir l'app : soit via TestFlight (compte payant),
soit en l'installant depuis ton Mac sur leur iPhone.

## 5. Étapes de développement et état

| Étape | Contenu | État |
|---|---|---|
| 1. Architecture | modules, schéma SQL, sécurité | ✅ |
| 2. Identité visuelle | thème « lever de soleil », composants en relief, icône | ✅ |
| 3. Réveils | AlarmKit, répétition, sonneries, repli, détection à l'ouverture | ✅ |
| 4. Missions | 8 missions + validateurs capteurs + références photo/QR | ✅ |
| 5. Multijoueur | amis par code, défis 3 modes, manches temps réel, classement | ✅ |
| 6. 3D | chambre/dortoir low-poly, personnage articulé, 6 animations | ✅ |
| 7. Stats & social | historique, séries, niveaux, déblocages, classement amis | ✅ |
| 8. Tests | `DeboutCore` (XCTest), backend SQL (scénario 3 joueurs) | ✅ SQL exécuté / ⚠️ Swift à compiler sur Mac |

### Prochaines itérations proposées
- Widget + Live Activity (compte à rebours avant le réveil, classement en direct).
- Push serveur (Edge Function) quand un ami gagne ou t'invite.
- Sign in with Apple.
- Animations de personnage enrichies (modèles USDZ réalisés dans Blender/Reality Composer).
- Mode « revanche » et saisons de classement.
