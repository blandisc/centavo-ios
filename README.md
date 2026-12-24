<p align="center">
  <img src="Centavo/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="Al día app icon">
</p>

<h1 align="center">Al día.</h1>
<p align="center"><strong>Know where your money goes.</strong></p>
<p align="center">A local-first spending journal for iPhone, designed around everyday payments.</p>
<p align="center"><a href="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml"><img alt="CI build" src="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml/badge.svg"></a></p>
<p align="center">iOS 26+ · SwiftUI · Spanish & English</p>

<p align="center">
  <img src="docs/showcase/today.png" width="235" alt="Today: daily spending allowance and spending categories">
  <img src="docs/showcase/budget.png" width="235" alt="Monthly budget and daily spending strategy">
  <img src="docs/showcase/wallet.png" width="235" alt="Guided Apple Wallet automation setup">
</p>
<p align="center"><sub>Actual simulator captures from the app's automated UI tests, using fictional demo data.</sub></p>

## Spend with clarity

Al día answers a simple question: **how much can I spend today?** Set a monthly budget and see what remains, without opening a spreadsheet or linking a bank account. The interface feels like a paper receipt: brass accents, dark surfaces, monospaced typography and native iOS controls.

- **Today's allowance.** Understand what you can spend now, based on your budget, previous spending and remaining days.
- **Your month at a glance.** Switch between the ticket-style view and calendar, explore past months and see spending by category. Other currencies remain separate.
- **Capture with less friction.** Use an Apple Shortcuts automation to log supported Wallet transactions, or add cash and other purchases manually.
- **Make it yours.** Set budgets, manage recurring expenses and payment methods, remember categories by merchant, and ask Siri how much you've spent or have left.
- **Keep control of your data.** On-device SwiftData storage, CSV export and an optional password-protected backup to a chosen folder. Private iCloud synchronization is supported with the appropriate signing configuration.

## How Apple Wallet capture works

1. Open the in-app guide and create a **Transaction** automation in Apple Shortcuts.
2. Pass the payment amount, merchant and card to the app's **Log Expense** (`Registrar gasto`) App Intent.
3. After a supported payment, the intent records the expense on-device and can report the remaining budget.

This automation has to be set up by the user. Al día does not connect directly to banks or capture every card or online transaction. You can enter any missed payment manually.

## Built with native Apple technologies

| Area | Implementation |
| --- | --- |
| Interface | SwiftUI, native iOS controls, a receipt-inspired design system |
| Persistence | SwiftData; optional private iCloud synchronization |
| Automation | App Intents, Apple Shortcuts and Siri |
| App structure | Tested, UI-independent spending and budgeting logic in `CentavoCore` |
| Project and CI | XcodeGen, GitHub Actions, package and app builds, simulator UI tests |

## Build from source

Requires macOS, Xcode 27, XcodeGen and an iOS 26+ deployment target.

```bash
brew install xcodegen
Tools/verify.sh
```

The verification script checks the core package and generates and builds the iOS project. Linux supports the package checks only:

```bash
Tools/verify.sh package
```

A paid Apple Developer account is needed for the standard signing configuration with iCloud. A free account can use the alternative entitlement configuration (shared Keychain only, without iCloud or App Group), keeping expenses on the device:

```bash
xcodebuild -scheme Centavo -configuration Release -destination 'platform=iOS,id=<your iPhone>' -allowProvisioningUpdates DEVELOPMENT_TEAM=<your team> CODE_SIGN_ENTITLEMENTS=Centavo/CentavoGratis.entitlements build
```

The entitlement override applies to the app and widget targets, which share the Keychain group. CI verifies the package and app build on pushes to `main` and pull requests; simulator UI tests run on pushes to `main`.

## Repository guide

| Directory | Responsibility |
| --- | --- |
| `Centavo/` | App, SwiftData models and App Intents |
| `Centavo/Theme/` | Design system and shared visual elements |
| `CentavoWidgets/` | Widgets |
| `Packages/CentavoCore/` | Money, categories, budgets, calendar, CSV and capture logic |
| `docs/` | Product decisions, design and research |
| `project.yml` | XcodeGen configuration |

The product is called **Al día**. The repository and Xcode targets retain the internal name **Centavo**. The former “Mi dinero” screens are retired; existing data is preserved in backups.

<p align="center"><sub>Built for everyday life.</sub></p>
