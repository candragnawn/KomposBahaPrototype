---
description: Project context and token-efficient development workflow for KomposBahaPrototype (GoBaha)
---

# KomposBahaPrototype (GoBaha) — Project Rules

## Tech Stack & Architecture
- **Framework**: Flutter (Dart SDK `^3.13.3`)
- **State Management**: `provider` (`AppProvider` in `lib/presentation/providers/app_provider.dart`)
- **Local Persistence**: `shared_preferences` via `DatabaseService` (`lib/data/services/database_service.dart`), with initial data in `lib/data/seed/seed_data.dart`
- **Structure**:
  - `lib/core/` — constants (`app_colors.dart`, `app_spacing.dart`, `app_assets.dart`, `app_typography.dart`) & utils (`security.dart`, `id_generator.dart`, `formatters.dart`)
  - `lib/data/` — `models/` (`order_model.dart`, `reward_model.dart`, `settings_model.dart`, `user_model.dart`, `misc_models.dart`), `services/`, `seed/`
  - `lib/presentation/` — `providers/`, `widgets/common/` (`kb_widgets.dart`, `custom_button.dart`, `kb_image.dart`), `screens/` grouped by role (`warga/`, `driver/`, `tps/`, `admin/`, `auth/`, `common/`, `onboarding/`, `splash/`)

## Token-Efficient & High-Precision Workflow
1. **Query Graphify first**: Before scanning multiple files for architecture, callers, or symbol locations, query `graphify-out/graph.json` (e.g., `graphify def`, `graphify callers`, `graphify query`). After major code changes, run `graphify update`.
2. **Use Dart MCP / Static Analysis**: Verify edits with `dart analyze` (or Dart MCP `analyze_files`) rather than guessing types or imports.
3. **Use Context7 for package docs**: Look up version-specific Flutter/Dart package APIs via Context7 instead of relying on stale assumptions.
4. **Reuse shared UI & constants**: Always prefer existing widgets in `lib/presentation/widgets/common/kb_widgets.dart` and design tokens in `lib/core/constants/`.
