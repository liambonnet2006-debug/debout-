# Debout ☀️ — le réveil compétitif

Application iOS native (Swift/SwiftUI, iOS 26) : programme un réveil avec tes amis. Le premier à accomplir sa mission gagne la manche : pompes, squats, marche, QR code ou code-barres dans une autre pièce, photo du lit fait, calcul, mémoire…

Chaque joueur a un personnage 3D low-poly dans sa chambre. Il dort, se lève, fait sa mission et célèbre sa victoire.

| Document | Contenu |
|---|---|
| [`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md) | **Installation définitive, App Store, TestFlight, coûts, certificats, démarches Apple, domaine des invitations, publication des mises à jour** |
| [`docs/TESTING.md`](docs/TESTING.md) | Ce qui a réellement été testé / ce qui reste à tester sur iPhone |
| [`SECURITY.md`](SECURITY.md) | Audit de sécurité et de confidentialité |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Architecture, règles de compétition, limites d'iOS |

## Récupérer le projet

Dépôt : https://github.com/liambonnet2006-debug/debout-

```bash
git clone https://github.com/liambonnet2006-debug/debout-.git Debout
cd Debout
```

Chaque push lance le workflow **CI** sur un Mac GitHub (Xcode 26) : tests du cœur, de la base et du site, compilation de l'app et archive Release pour iPhone. Les erreurs éventuelles sont aussi publiées dans les branches `ci-logs-build` et `ci-logs-archive`.

## Démarrage rapide (développement sur ton iPhone)

Prérequis :
- un Mac avec **Xcode 26** et un **iPhone sous iOS 26** ;
- `brew install xcodegen` ;
- un projet [Supabase](https://supabase.com) pour le multijoueur.

```bash
# 1. Backend : exécuter les migrations dans l'ordre (SQL Editor ou « supabase db push »)
#    supabase/migrations/20261211000000_init.sql
#    supabase/migrations/20261212000000_v2_distribution.sql
#    supabase/migrations/20261213000000_hardening.sql

# 2. Configuration
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # puis remplir (ignoré par git)

# 3. Projet Xcode
xcodegen generate && open Debout.xcodeproj
```

Dans `Config/Secrets.xcconfig` :

| Clé | Exemple | Remarque |
|---|---|---|
| `DEBOUT_BUNDLE_ID` | `fr.tonnom.debout` | **Définitif** une fois publié |
| `DEBOUT_TEAM_ID` | `ABCDE12345` | developer.apple.com → Membership |
| `SUPABASE_HOST` | `xxxx.supabase.co` | Sans `https://` |
| `SUPABASE_ANON_KEY` | `eyJ…` | Clé **anon** uniquement. L'app refuse une clé `service_role` |
| `DEBOUT_INVITE_DOMAIN` | `debout.app` | Domaine des liens d'invitation |
| `DEBOUT_APP_STORE_ID` | `6740000000` | Une fois l'app créée dans App Store Connect |

> **Compte Apple gratuit** : l'app expire au bout de 7 jours, et ni Screen Time ni les Universal Links ne sont disponibles. Mets `DEBOUT_SIGNING_VARIANT = Free` dans `Config/Secrets.xcconfig`. Pour une installation **définitive**, suis `docs/DISTRIBUTION.md` (Apple Developer Program + App Store).

## Site des invitations

`web/` contient le site statique qui sert :
- les pages `https://<domaine>/invite/CODE`, pour les amis qui n'ont pas encore l'app ;
- le fichier `apple-app-site-association`, pour les Universal Links ;
- la politique de confidentialité.

Il est déployable sur Netlify (`netlify.toml`) avec les variables décrites dans `docs/DISTRIBUTION.md`, étape D.

```bash
DEBOUT_TEAM_ID=… DEBOUT_BUNDLE_ID=… SUPABASE_HOST=… SUPABASE_ANON_KEY=… node web/build.mjs   # → web/dist
```

## Tests

```bash
cd Packages/DeboutCore && swift test   # cœur métier : 54 tests
supabase/tests/run.sh                  # migrations + scénarios multi-joueurs + durcissement (PostgreSQL ≥ 14)
web/tests/run.sh                       # page d'invitation dans Chromium + vraie fonction SQL (Playwright)
```

Le workflow GitHub `CI` lance ces trois suites et **compile l'app iOS** sur un Mac GitHub à chaque push.

## Publier une mise à jour

```bash
tools/bump_version.sh patch && git commit -am "1.0.1" && git tag v1.0.1 && git push --tags
```

Ces commandes déclenchent un build TestFlight automatique ; la soumission à l'App Store se lance via le workflow `Release`. Détails : `docs/DISTRIBUTION.md`, section 5.

## Utilisation au quotidien

1. **Réveils** → `+` :
   - choisis l'heure, les jours, la sonnerie et la mission (classées en *Physique*, *Réflexion* et *Se déplacer*, avec leur fiabilité affichée) ;
   - « Tester la mission » permet de vérifier la veille que tout fonctionne.
2. **Amis** → **Créer un défi** : un lien d'invitation est généré automatiquement. Envoie-le sur WhatsApp, Instagram, Snapchat, Messenger ou iMessage.
3. Le matin, touche **Mission** sur l'alarme (ou ouvre Debout). L'écran en direct montre :
   - qui dort, qui est en mission, qui est hors ligne ;
   - le classement, calculé par le serveur.
4. **Historique** : chaque manche garde son classement et un journal horodaté par le serveur.
