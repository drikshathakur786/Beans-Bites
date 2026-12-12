<div align="center">

<img src="assets/beans-bites-brew.gif" alt="Beans & Bites cozy pour-over animation" width="760" style="border-radius: 16px;" />

<br/><br/>

# ☕ Beans & Bites

**Your daily coffee ritual — simple, guided, and on-device.**

`Swift 5` &nbsp;·&nbsp; `SwiftUI` &nbsp;·&nbsp; `SwiftData` &nbsp;·&nbsp; `Apple Vision` &nbsp;·&nbsp; `UserNotifications` &nbsp;·&nbsp; `iOS 17+ / iOS 26 Liquid Glass`

</div>

---

## Why Beans & Bites

Great specialty coffee shouldn't feel intimidating. **Beans & Bites** guides first-time brewers and coffee lovers step by step — from scanning a coffee bag and chatting with a barista assistant to live pour timers, taste logging, and local reminders — all wrapped in a calm, native iOS interface.

---

## Key Features

| Feature | What It Does |
|---|---|
| **Guided Brew Timer** | Step-by-step phase timers with haptics for Pour Over, V60, Espresso, AeroPress, French Press, Cold Brew, Latte, and Flat White |
| **Barista Chat** | Choose-first + free-form coffee chatbot for recipe matches, ratio math, sour/bitter troubleshooting, and Bean Cellar picks |
| **Bean Cellar & Bag Scanner** | On-device Apple Vision OCR scans coffee bag labels (origin, roast, notes) straight into your SwiftData cellar |
| **Taste Radar & SCA Log** | Log sensory ratings and SCA flavor notes after brewing to see your palate evolve on a live radar chart |
| **Native Brew Notifications** | Local timer-complete alerts when a brew finishes plus customizable daily coffee reminders |
| **Custom Recipes & Community** | Build recipes with your own dose, ratio, and steps, save favorites, and share with the community |

---

## Tech Stack

| Layer | Technology |
|---|---|
| **Language & UI** | Swift 5, SwiftUI, iOS 26 Liquid Glass (`.glassEffect` with `.ultraThinMaterial` fallback for iOS 17–25) |
| **Architecture & State** | MVVM + Combine + `AppDataStore` |
| **Persistence** | SwiftData (`CoffeeBeanEntity`, `BrewSessionEntity`) + offline JSON & Documents storage |
| **On-Device Vision & Chat** | Apple Vision text recognition (`VNRecognizeTextRequest`) + on-device `BaristaChatViewModel` |
| **Charts & Sensory UI** | Swift Charts + custom `Canvas` SCA Flavor Wheel + UIKit Haptics |
| **Notifications** | `UserNotifications` (`UNUserNotificationCenter` timer alerts & daily reminders) |

---

## How the Backend Works (Local-First Architecture)

**Beans & Bites** uses a **100% on-device, local-first backend** — no remote server, API keys, or cloud lock-in required — organized into three persistence layers:

1. **SwiftData (`CoffeeModelContainer`)**: On-device SQLite persistence for structured relational data (`CoffeeBeanEntity` for scanned bean bags & freshness tracking, and `BrewSessionEntity` for brew logs & sensory ratings feeding the Taste Radar). Includes an automatic in-memory fallback if disk init fails.
2. **Documents JSON & Media Store (`AppDataStore` · `AuthDataModel` · `UserDataModel`)**: Serializes app state (`app_state.json`), auth sessions (`auth_session.json`), custom recipe drafts (`structured_recipe_drafts.json`), and user-picked JPEGs inside the app's sandboxed `Documents/` directory. Bundled `AuthenticRecipeCatalog` + `CoffeeSampleData.json` automatically merge on launch without overwriting user data, and switching accounts clears previous user entities to keep sessions isolated.
3. **`UserDefaults`**: Stores lightweight preferences such as onboarding state, saved brew templates, and daily/timer notification schedules.

---

## Project Structure

```text
Beans&Bites/
├── Features/
│   ├── BaristaChat/    # Conversational coffee assistant & ratio/dial-in engine
│   ├── Brew/           # Guided brew timer, setup & SCA flavor wheel
│   ├── Cellar/         # SwiftData coffee bag inventory
│   ├── Scanner/        # Apple Vision on-device coffee bag OCR
│   ├── Insights/       # Live SwiftData sensory radar analytics
│   ├── History/        # Past brew logs & session details
│   └── Onboarding/     # First-run welcome flow
├── Core/
│   ├── Notifications/  # UNUserNotificationCenter reminders & timer alerts
│   └── Storage/        # SwiftData models & container
├── Data Models/        # AppDataStore, AuthenticRecipeCatalog & domain models
└── UI/                 # Home, Brew, Community, Profile, Liquid Glass theme
```

---

## Getting Started

1. Clone the repository and open `Beans&Bites.xcodeproj` in Xcode.
2. Select an iOS Simulator or iPhone running **iOS 17+** (supports **iOS 26 Liquid Glass** natively).
3. Run the app — everything works offline out of the box, and you can tap **Explore as Demo Barista** on the sign-in screen for instant access.
