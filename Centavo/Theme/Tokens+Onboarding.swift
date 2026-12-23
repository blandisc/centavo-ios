import SwiftUI

// Measures of the step-by-step flows: the first-time welcome (OnboardingView) and the Wallet
// setup guide (SetupGuideView), with the floating guide that follows the person into Atajos
// (GuideCompanion). Pages are scrolled, so nothing here is a fixed height; sizes are the
// *base* of an `@ScaledMetric`, growing with the pencil of the person who sets a big text size.

extension Theme.Size {
    /// Scaled. Side of the brass emblem tile that heads each step page (welcome and guide).
    /// About one title line tall: short titles («Conecta el importe») still fit on one line
    /// on an iPhone 17 Pro at the default text size, with `Theme.Space.m` beside them.
    static let stepEmblem: CGFloat = 44
    /// Scaled. The brass circle with an action's number over each screenshot of the iOS 27
    /// guide («1», «2»): a little more than one line of `.bodyStrong`.
    static let stepBadge: CGFloat = 26
    /// How far above its place an example's Wallet notice starts, before it drops.
    static let noticeDrop: CGFloat = 36
    /// Room over the figure for that notice, in two columns, where the title is on the other side.
    static let noticeRoom: CGFloat = 84
    /// How small the notice gets as it lands on its day (fraction of its size).
    static let noticeFold: CGFloat = 0.12
    /// Scaled. Wallet's icon in an example's notice, as big as the iPhone draws one.
    static let noticeIcon: CGFloat = 38
    /// The dot on a day a fixed expense is charged.
    static let chargeDot: CGFloat = 5
    /// How small the notice is as it comes out of the drawn iPhone, and how far under its place.
    static let noticeBirth: CGFloat = 0.45
    static let noticeRise: CGFloat = 70
    /// The ring that opens on the day something landed on.
    static let landingRing: CGFloat = 44
    static let landingRingFrom: CGFloat = 0.15
    /// Height of the drawing of a payment, and of the backup's.
    static let stageArt: CGFloat = 220
    /// Shorter than this it no longer reads: on an iPhone SE the page goes without it.
    static let stageArtLeast: CGFloat = 120
    /// The floating guide's card, in points (rendered at `companionScale`): a portrait 3:4
    /// picture, big enough type that it still reads in the small Picture in Picture window.
    static let companionCard = CGSize(width: 360, height: 480)
    /// Pixels per point of the floating guide's card.
    static let companionScale: CGFloat = 2
    /// Scaled. Width and height of the floating guide's thumbnail on a guide step (3:4).
    static let companionThumbWidth: CGFloat = 66
    static let companionThumbHeight: CGFloat = 88
    /// The most height the floating guide's instruction may take; past it the instruction
    /// steps down a size instead of being cut, and the screenshot takes whatever is left.
    static let companionTextBudget: CGFloat = 196
    /// Height of the floating guide's progress bar: one segment per guide step. About 2 pt
    /// in the window, the least that still reads as a bar.
    static let companionProgress: CGFloat = 6
    /// Side of the brass emblem tile that fills the floating guide's stage when a picture has
    /// no screenshot: the guide's own step emblem, drawn big.
    static let companionEmblem: CGFloat = 132
}

extension Theme.Symbol {
    /// The floating guide's stage when a picture has no screenshot: the step's symbol, big,
    /// inside its emblem tile. Regular, not light: a light stroke thins out in the window.
    static let companionStage: Font = .system(size: 60, weight: .regular)
}

extension Theme {
    /// Type of the floating guide's pictures. They are read in a window a third of the screen
    /// wide (about 0.36×), so everything is drawn bigger than on a screen, and the card pins
    /// the text size: these are fixed sizes for a picture, not roles that grow.
    enum Companion {
        /// The instruction, largest first: the card takes the biggest one that fits
        /// `Theme.Size.companionTextBudget`, so a long instruction is never cut.
        static let instruction: [Font] = [
            .ticket(28, weight: .semibold, relativeTo: .title),
            .ticket(24, weight: .semibold, relativeTo: .title2),
            .ticket(21, weight: .semibold, relativeTo: .title3),
            .ticket(19, weight: .semibold, relativeTo: .title3),
        ]
        /// «PASO 3 DE 8», in brass: it is how the person knows where the playing guide is.
        static let stepNumber: Font = .ticket(17, weight: .semibold, relativeTo: .footnote)
        /// The step's title under it, in ink: grey did not read in the window (user research).
        static let stepTitle: Font = .ticket(18, weight: .medium, relativeTo: .body)
        /// «ASÍ DEBE VERSE», the tag of a result picture.
        static let tag: Font = .ticket(16, weight: .semibold, relativeTo: .footnote)
    }
}

extension Theme.Size {
    /// A fixed expense's stamp lands from this size on its day.
    static let stampFrom: CGFloat = 1.6
}

extension Theme.Opacity {
    /// 0.26: what the budget gives a day, behind what went.
    static let dayShare: Double = 0.26
}

extension Theme.Motion {
    /// The welcome and «Cómo funciona»: the boleto filling, and a payment arriving.
    enum Onboarding {
        /// A day's cell reaching its height, one day after the other.
        static func cell(_ number: Int, wait: Double = 0) -> Animation {
            .smooth(duration: 0.5).delay(wait + Double(number) * 0.014)
        }
        /// The Wallet notice dropping in from the top.
        static let noticeIn: Animation = .smooth(duration: 0.5)
        /// The notice going into today's cell, and fading as it gets there.
        static let fly: Animation = .easeInOut(duration: 0.6)
        static let noticeGone: Animation = .easeOut(duration: 0.22).delay(0.38)
        /// The figure going down and the payment joining the list.
        static let land: Animation = .smooth(duration: 0.6)
        /// Pauses, in seconds: before anything moves, while the boleto fills, while a notice is
        /// read, while it flies, and after it lands.
        static let start: Double = 0.2
        static let filling: Double = 1.7
        static let noticeShown: Double = 1.4
        static let flight: Double = 0.55
        static let afterLanding: Double = 1.5
        /// The drawing of a payment: its length, and when the notice comes (the check is there).
        static let pay: Double = 2.8
        static let paid: Double = 2.9
        /// The drawing of the backup.
        static let backup: Double = 4
        /// The ring on the day something landed on.
        static let ring: Animation = .easeOut(duration: 0.7)
        /// Light going over the month as the budget is shared out.
        static let glint: Animation = .easeInOut(duration: 0.9)
        /// The digits of a budget picked with a tap, before the field takes them back.
        static let rolled: Double = 0.7
        /// The day's head printing on the last page, left to right.
        static let print: Animation = .linear(duration: 0.55).delay(0.35)
        /// A fixed expense lands on its day once its sheet is gone.
        static let afterSheet: Double = 0.4
        /// The welcome turning into «Hoy»: its pieces going to their place, and it giving way.
        static let become: Animation = .smooth(duration: 0.6)
        static let giveWay: Animation = .easeOut(duration: 0.25)
        /// With no slide to wait for («Reducir movimiento»), seconds before the new page's title
        /// takes VoiceOver's focus and the buttons answer again: one drawing of the new page.
        static let pageSettle: Double = 0.1
    }

    /// The floating guide: seconds each picture stays when it plays by itself.
    static let companionPage: Double = 8
    /// Half a second into a picture: where a skip lands, clear of the frame before it.
    static let companionSettle: Double = 0.5
    /// A jump of the player longer than this is the window's ⏩ / ⏪, not playing along.
    static let companionJump: Double = 3
    /// Seconds the floating guide's video takes to fade one picture into the next; it ends
    /// as the next picture starts, so a skip (at `companionSettle`) lands on a clean picture.
    static let companionFade: Double = 0.4
    /// In-between frames of that fade.
    static let companionFadeSteps = 8
    /// How long before its fade a picture with something to tap stops and waits for ▶︎.
    static let companionHold: Double = 0.15
    /// Seconds to wait for the window before opening Atajos without it.
    static let companionFallback: Double = 1.2
}
