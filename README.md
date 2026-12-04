# HomeFlow

[![Codemagic](https://api.codemagic.io/apps/6b12148a70ce57c34ba0cbd2/ios-validation/status_badge.svg)](https://codemagic.io/apps/6b12148a70ce57c34ba0cbd2/ios-validation/latest_build)
![iOS 26+](https://img.shields.io/badge/iOS-26%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)

Application iOS 26 (Swift 6, SwiftUI, SwiftData, Liquid Glass) pour organiser le ménage d'un logement, seul ou en famille. Elle est entièrement gratuite : pas d'achat, pas de publicité, pas de pistage, pas de compte à créer.

## Fonctionnalités

- **Pièces et éléments** : 15 modèles de pièces (cuisine, salle de bain, chambre…) avec des suggestions d'éléments, ou des pièces personnalisées (icône, couleur, ordre).
- **Fréquences réalistes** : tous les jours, toutes les semaines, tous les 3 mois, ou personnalisée. L'échéance est toujours calculée à partir de la date *réelle* du dernier nettoyage, avec le calendrier (un mois n'est pas 30 jours).
- **Nettoyé / Reporter** : valider un nettoyage (et l'annuler, le corriger ou ajouter une note), ou repousser un rappel sans fausser l'historique.
- **Mode famille** : membres, tâche pour tout le monde, pour une personne désignée ou en rotation automatique, écran « Qui doit faire quoi ? », profil associé à chaque iPhone.
- **Synchronisation iCloud** entre les iPhone de la famille (CloudKit, partage `CKShare`), uniquement dans un build signé (voir plus bas).
- **Notifications locales** : rappel par tâche, résumé du jour, rappel des retards, actions « Nettoyé » et « Reporter à demain » directement dans la notification.
- **Tableau de bord, historique, statistiques**, widget d'écran d'accueil et d'écran verrouillé, export JSON des données.
- Mode sombre, Dynamic Type, VoiceOver.

## Installation

Les builds du workflow `ios-validation` produisent deux IPA non signés (onglet *Artifacts* du build Codemagic) :

- `HomeFlow-sidestore.ipa` : à installer avec [SideStore](https://sidestore.io) ou AltStore, qui le signent avec votre identifiant Apple. La synchronisation iCloud y est désactivée (un compte Apple gratuit n'a pas accès à CloudKit) ; tout le reste fonctionne en local.
- `HomeFlow-unsigned.ipa` : la même app sans aucune signature, pour un autre outil.

## Compiler

Prérequis : macOS avec Xcode 26 ou plus récent, et [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open HomeFlow.xcodeproj
```

Pour compiler sur votre propre compte, remplacez le préfixe d'identifiant `fr.arthurp` dans `project.yml` et `Config/*.entitlements`.

## Structure

| Dossier | Rôle |
|---|---|
| `Packages/HomeFlowCore` | Logique métier pure (Foundation) : récurrences, statuts, reports, rotations, planification des notifications, statistiques, modèles de pièces, conflits, export. Testée sous Linux et macOS (`swift test`). |
| `App/Models`, `App/Persistence` | Entités SwiftData reliées par UUID stables. La synchronisation automatique de SwiftData est désactivée. |
| `App/Services` | `HomeStore` (point d'entrée unique de toutes les modifications), `NotificationManager`, préférences propres à l'appareil, données du widget. |
| `App/Sync` | `CloudSyncService` (`CKSyncEngine`, bases privée et partagée, `CKShare` de zone) et `RecordMapper`. |
| `App/Views`, `App/DesignSystem` | Interface SwiftUI : Accueil, Pièces, Historique, Réglages, Famille, premier lancement. |
| `Widget` | Widget WidgetKit en lecture seule, alimenté par un JSON publié dans le groupe d'apps. |
| `Tests/HomeFlowTests` | Tests d'intégration iOS (SwiftData en mémoire et `HomeStore`). |

## Règles métier clés

- Prochaine échéance = jour du dernier nettoyage réel + fréquence (calculée avec `Calendar`), à l'heure du rappel.
- L'état d'un élément est **dérivé** de l'historique : dernier nettoyage, échéance et prochain responsable de rotation. Corriger ou annuler un nettoyage recalcule tout.
- « Reporter » décale seulement le rappel. Le dernier nettoyage, la fréquence et la rotation ne changent pas.
- La rotation avance à partir du responsable du cycle terminé, uniquement après un nettoyage validé. Les membres inactifs ou exclus sont sautés.

## Synchronisation familiale (CloudKit)

Chaque foyer synchronisé occupe une zone `household-<uuid>` dans la base iCloud privée de son créateur. Pour inviter des membres, on partage la zone avec un `CKShare` (feuille système `UICloudSharingController`). Les invités acceptent le lien, et le foyer arrive dans leur base partagée.

Gestion des conflits :
- l'historique est en ajout seul : deux nettoyages simultanés donnent deux entrées, et le résultat est identique partout ;
- pour les autres enregistrements, la modification la plus récente l'emporte (départage déterministe par appareil).

**La synchronisation n'est active que dans un build signé avec la capacité iCloud.** Dans un IPA non signé ou installé via SideStore, l'app fonctionne entièrement en local, mode famille compris, et l'explique dans Réglages.

### Prérequis pour activer CloudKit (build signé)

1. Un compte Apple Developer payant (le compte gratuit ne permet pas CloudKit).
2. Dans Certificates, Identifiers & Profiles :
   - App ID `fr.arthurp.homeflow` avec **iCloud (CloudKit)** et **App Groups** activés ;
   - conteneur `iCloud.fr.arthurp.homeflow` ;
   - groupe `group.fr.arthurp.homeflow` ;
   - App ID `fr.arthurp.homeflow.widget` avec App Groups.
3. Dans Codemagic :
   - une intégration App Store Connect nommée **`HomeFlow ASC`** ;
   - un groupe de variables **`homeflow_signing`** contenant `CERTIFICATE_PRIVATE_KEY` (clé privée du certificat de distribution).
4. Lancer le workflow `ios-signed`. Il passe `HF_CLOUDKIT_CONTAINER` et `Config/HomeFlow-CloudKit.entitlements` à l'app uniquement.
5. Au premier usage, le schéma CloudKit se crée en environnement *Development*. Le déployer en *Production* depuis la console CloudKit avant une diffusion TestFlight ou App Store.

## Notifications

Elles sont uniquement locales (`UserNotifications`) :
- rappel par élément ;
- résumé quotidien (7 jours programmés à l'avance) ;
- rappel groupé des retards ;
- actions rapides dans la notification : Nettoyé, Reporter à demain, Ouvrir.

Le plan est recalculé à chaque modification, au retour au premier plan et en arrière-plan (`BGAppRefreshTask`). Il reste sous 60 notifications en attente (iOS en accepte 64 au maximum) et garde en priorité les échéances les plus proches. En mode famille, chaque iPhone associé à un profil ne reçoit que les tâches de ce profil, et éventuellement les tâches communes.

## Codemagic

- `ios-validation` (sans certificat) : tests du Core, tests iOS sur simulateur, build Release `iphoneos`, `HomeFlow-unsigned.ipa` et `HomeFlow-sidestore.ipa`.
- `ios-signed` : IPA App Store signé avec CloudKit (voir les prérequis ci-dessus).

## Tests

La logique métier se teste sans Xcode, sous Linux ou macOS :

```sh
swift test --package-path Packages/HomeFlowCore
```

Les tests d'intégration iOS (`Tests/HomeFlowTests`) se lancent depuis Xcode ou avec `xcodebuild test -scheme HomeFlow`.
