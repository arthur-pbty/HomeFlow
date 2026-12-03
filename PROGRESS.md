# HomeFlow — état d'avancement

## Fait
- `Packages/HomeFlowCore` : logique métier pure (récurrences Calendar, statuts, reports,
  rotations familiales dérivées de l'historique, planificateur de notifications sous la
  limite iOS de 64, statistiques, modèles de pièces, conflits, export JSON, snapshot widget).
  `swift test --package-path Packages/HomeFlowCore` → 43 tests OK sous Linux.
- `project.yml` (XcodeGen, iOS 26), Info.plist, entitlements (avec/sans CloudKit), assets.
- App : modèles SwiftData, PersistenceController, AppConfiguration, DevicePreferences,
  HomeSnapshot, HomeStore (toutes les mutations), NotificationManager.

## Reste à faire
- Sync CKSyncEngine + CKShare (App/Sync), WidgetSnapshotWriter, AppDelegate/SceneDelegate
  (actions de notification, acceptation de partage), BGAppRefresh.
- Toutes les vues SwiftUI (onboarding, accueil, pièces, éléments, historique/stats,
  réglages, famille) avec Liquid Glass ; icône d'app.
- Widget WidgetKit, tests iOS (HomeFlowTests), codemagic.yaml, repo GitHub + build Codemagic.
