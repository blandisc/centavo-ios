<p align="center">English · <a href="README.es.md">Español</a></p>

<p align="center">
  <img src="Centavo/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="Al día app icon">
</p>

<h1 align="center">Al día.</h1>
<p align="center"><strong>Know where your money goes.</strong></p>
<p align="center">A spending journal for iPhone. No spreadsheet, no bank login.</p>
<p align="center"><a href="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml"><img alt="CI build" src="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml/badge.svg"></a></p>
<p align="center">iOS 26+ · SwiftUI · Spanish & English</p>

<p align="center">
  <img src="docs/showcase/today.png" width="235" alt="Today: daily spending allowance and spending categories">
  <img src="docs/showcase/charges.png" width="235" alt="Calendar with upcoming and paid charges">
  <img src="docs/showcase/wallet.png" width="235" alt="Guided Apple Wallet automation setup">
</p>
<p align="center"><sub>Actual simulator captures from the app's automated UI tests, using fictional demo data.</sub></p>

## Spend with clarity

Al día answers a simple question: **how much can I spend today?** Set a monthly budget and it gives you one number for the day. The interface feels like a paper receipt: brass accents, dark surfaces, monospaced typography and native iOS controls.

- **Today's allowance.** Understand what you can spend now, based on your budget, previous spending and remaining days.
- **Charges, before they land.** Rent, subscriptions and anything else that repeats live in one list and on the calendar. With a monthly budget, what's still to come this month is set aside from today's allowance.
- **Your month at a glance.** Switch between the ticket-style view and calendar, explore past months, and see spending and upcoming charges by day, and spending by category. Other currencies remain separate.
- **Capture with less friction.** Log Wallet payments with an Apple Shortcuts automation, and add cash and everything else by hand.
- **Make it yours.** Set budgets, manage payment methods, remember categories by merchant, and ask Siri how much you've spent or have left.
- **Keep control of your data.** On-device SwiftData storage, CSV export and an optional password-protected backup to a chosen folder. Sync through your private iCloud is optional.

## How Apple Wallet capture works

The in-app guide walks you through it, tap by tap. You set it up once.

- **iOS 27.** The shortcut comes ready-made. Add it to Apple Shortcuts and create the automation that runs it with each Wallet notification, online purchases included.
- **iOS 26.** Create an automation for contactless payments in Apple Shortcuts, and connect the amount and the merchant to **Log Expense**.

Then pay as usual: Al día logs the expense on your iPhone.

Apple doesn't let apps create this automation for you. Al día doesn't connect to your bank, and some payments may not come through: add those yourself with **+**.

## How repeating charges work

Turn on **Repeats** for an expense and choose how it is logged:

- **On its own.** For rent, cash or transfers. Al día logs it on its date.
- **When my payment arrives.** For cards in Wallet. Al día matches the payment to the charge, and asks when the match isn't clear.

Al día doesn't cancel subscriptions. **Stop repeating** only removes a charge from the app.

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

The product is called **Al día**. The repository and Xcode targets retain the internal name **Centavo**.

<p align="center"><sub>Built for everyday life.</sub></p>
