# Backlog and TODOs

- [ ] **Cross-Device Cloud Sync for Signatures**
  - **Why:** Enable users to access their scanned/drawn signatures and stamps on both the Chrome Extension and the Flutter Mobile App seamlessly.
  - **Pros:** High user convenience; scanning a signature on a phone instantly makes it available for signing on a laptop.
  - **Cons:** Adds server, authentication, and privacy compliance overhead.
  - **Context:** Currently, storage is siloed: Chrome Extension uses `chrome.storage.sync` (limited to Chrome profiles), and the Flutter app uses native storage. To sync, we should integrate a lightweight, secure cloud storage layer (e.g., Firebase, Supabase, or private WebDAV/Nextcloud).
  - **Depends on:** Core mobile app and extension MVP release.

- [ ] **Android 16+ Jetpack AppFunctions Wrapper (`androidx.appfunctions:1.0.0`)**
  - **Why:** Expose strongly typed, on-device capabilities (`getAgentUsageGuide`, `listSavedSignatures`, `prepareDocumentForSigning`) directly to authorized system AI agents (e.g. Gemini on Android 16+).
  - **Pros:** First-class structured agent discovery without UI scraping; reads `app_flutter/signatures` + `app_settings.json` directly and launches `freesign://sign?...` while keeping mandatory green-checkmark human confirmation.
  - **Cons:** Currently requires upgrading the Android toolchain beyond the project's pinned versions and verifying compatibility across 7 Flutter plugins that still apply legacy KGP.
  - **Context:** Tested on 2026-12-25 with `androidx.appfunctions:appfunctions:1.0.0` + `com.google.devtools.ksp` `2.3.16`; `:app:checkReleaseAarMetadata` failed because `appfunctions:1.0.0` requires **`compileSdk >= 37`** (SDK 37 not yet installed) and **AGP `>= 9.1.0`** (currently `9.0.1`). Re-attempt once Flutter/plugins support AGP 9.1+ and Android SDK 37 is installed.
  - **Depends on:** Installing Android SDK Platform 37, upgrading AGP to `9.1.0+`, and keeping KSP aligned with Kotlin (`2.3.20` / `2.3.16+`).
