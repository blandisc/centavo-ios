import SwiftUI

// Chart and geometry values of the main screen (boleto, «En qué se va», calendar, carousel).

extension Theme.Size {
    /// Gap between two days' cells of the boleto, and of the empty screen's strip of days.
    static let monthBarCellGap: CGFloat = 2
    /// Bars start this tall and grow to full: the full scale.
    static let barFullScale: CGFloat = 1
    /// A tile held under the finger (`TilePressButtonStyle`).
    static let pressedScale: CGFloat = 0.95
    /// The least width that splits in two columns: the open iPhone Duo lying down (951), not the
    /// same one standing up (669).
    static let twoColumns: CGFloat = 700
    /// A sheet this wide is on the open iPhone Duo: no iPhone standing up reaches it.
    static let wideSheet: CGFloat = 500
    /// A sheet shorter than this (the iPhone Duo's, closed or lying open, the iPhone SE's, the
    /// 13 mini's and the Pro's) has little room over its keyboard.
    static let shortSheetHeight: CGFloat = 780
    /// A page of the welcome with less than this in sight is the closed iPhone Duo's.
    static let shortWelcome: CGFloat = 430
    /// Scrolled this far, the ticket's head is gone and the bar says which month it is (M1).
    static let headGone: CGFloat = 44
    /// How many categories «En qué se va» shows before «2 más ⌄» (H2, 2026-12-22).
    static let shareFirstLines = 3
    /// The line under the tab in use («Boleto / Calendario»).
    static let tabUnderline: CGFloat = 1.5
    /// Room on either side of «hoy» under the boleto before «1» or the month's last day gives way.
    static let axisClearance: CGFloat = 34

    /// Scaled. Height of the split bar in «En qué se va».
    static let shareBar: CGFloat = 10
    /// The narrowest a category piece of the split bar may be (1 % still shows).
    static let minimumBarWidth: CGFloat = 3
    /// Scaled. Width of a category's icon column under the bar: the same as `Size.glyph`, so
    /// the names start on the line of the Wallet row and the day headers.
    static let shareIconColumn: CGFloat = 14
    /// Scaled. Least height of a category line under the bar. Drawn at 29 pt on purpose, not the
    /// 44 pt of a row (owner's decision, 2026-11-11): five lines fit without scrolling and they sit
    /// flush against each other. Touched at 44 (X4-B, 2026-11-20): the first and the last reach
    /// out by the rest, and a touch in between goes to the nearest line (`ShareBarChart`).
    static let shareRow: CGFloat = 29
    /// Scaled. Height of the mosaic of «En qué se va».
    static let shareChartHeight: CGFloat = 171
    /// The tallest the chart may grow with Dynamic Type.
    static let shareChartMaxHeight: CGFloat = 260
    /// The gap between mosaic blocks.
    static let mosaicGap: CGFloat = 3
    /// Width of the card a mosaic block opens when pressed and held: wide enough for a long name
    /// and a large amount, which the block itself may have had no room for.
    static let mosaicPreviewWidth: CGFloat = 260

    /// Scaled. Height of the budget page's blank ticket.
    static let budgetBar: CGFloat = 84
    /// The tallest the budget page's blank ticket may grow with Dynamic Type.
    static let budgetBarMaxHeight: CGFloat = 132

    /// The most of the carousel's bottom edge that fades while its height follows a swipe
    /// (halfway through it; none at rest).
    static let carouselFold: CGFloat = 28

    /// Scaled. Height of «Menos devoluciones», the line under «En qué se va».
    static let shareReturnedLine: CGFloat = 16
}

extension Theme.Opacity {
    /// 0.65: the dimmest breath of today's tile.
    static let tileBreath: Double = 0.65
    /// 0.2: the brass behind an expense that was just written down.
    static let landed: Double = 0.2
}

extension Theme.Space {
    /// −10 pt. Pulls a 44 pt row into the air around it.
    static let tuck: CGFloat = -10
    /// The hero figure's line is taller than its digits (22 pt of air over them and 19 under, at
    /// 68 pt): trimmed so its caption and the sentence under it sit close to the figure and read
    /// as one block (H7, 2026-12-22).
    static let heroTrimTop: CGFloat = -14
    static let heroTrim: CGFloat = -10
    /// 2 pt. Between a tab's word and the line under it («Boleto / Calendario»).
    static let tabLine: CGFloat = 2
}

extension Theme.Motion {
    /// Seconds «Deshacer» stays after a delete; longer with VoiceOver, to reach it.
    static let undoSeconds: Double = 6
    static let undoLongSeconds: Double = 15
    /// With VoiceOver, «Borraste…» is said this long after the bar comes: once the expense's
    /// sheet has closed, whose own announcement cut it short (2026-11-18).
    static let undoAnnounceDelay: Double = 0.6
    /// An expense just written down (M2, 2026-12-23): the figure, today's cell and the categories
    /// move together once its sheet is gone, and its row lights up and goes quiet again.
    static let add: Animation = fold
    static let landedIn: Animation = .easeOut(duration: 0.25)
    static let landedOut: Animation = .easeInOut(duration: 0.9)
    static let landedSeconds: Double = 0.9
    /// Another month (M1, 2026-12-23): the figure rolls and the cells grow or shrink to its days.
    static let month: Animation = .smooth(duration: 0.45)
    /// A panel folding or unfolding in place: slow enough to follow, no bounce.
    static let fold: Animation = .smooth(duration: foldSeconds)
    static let foldSeconds: Double = 0.42
    /// «Ver cuenta» (owner, 2026-12-24: «un poquito más suave»): starts and stops gently, and a tap
    /// halfway turns it back from where it is.
    static let uncover: Animation = .timingCurve(0.4, 0, 0.2, 1, duration: 0.55)
    /// The soft edge is gone over the last eighth of the way.
    static let uncoverEdgeIn: CGFloat = 8
    /// What unfolds shows once there is room for it, so it never draws over what is moving
    /// down below; folding, it goes first and the room closes after (owner, 2026-10-29).
    static let revealIn: Animation = .easeOut(duration: 0.22).delay(0.2)
    static let revealOut: Animation = .easeIn(duration: revealOutSeconds)
    static let revealOutSeconds: Double = 0.12
    /// The room of what folds closes once it is gone: what comes up never crosses it.
    static let foldAway: Animation = fold.delay(revealOutSeconds)
    /// How long «Hoy» takes to lay itself out on opening; before then nothing slides into place.
    static let settleSeconds: Double = 1
    /// A tile sinking under the finger and back: short enough to never trail the choice.
    static let press: Animation = .snappy(duration: 0.12)
}



extension AnyTransition {
    /// What a panel shows when it unfolds (`Theme.Motion.fold`): fades in after the room
    /// opens, fades out before it closes. Use it for every fold, so they all move alike.
    static var unfold: AnyTransition {
        .asymmetric(insertion: .opacity.animation(Theme.Motion.revealIn),
                    removal: .opacity.animation(Theme.Motion.revealOut))
    }
}

extension AnyTransition {
    /// The sum under the tabs (CU2, owner, 2026-12-24): its lines stay where they will be read and
    /// are uncovered from the top as the page makes room, with a soft lower edge; closing covers them
    /// back up. It replaces the receipt of 2026-11-08, whose lines ran past under the cut.
    static var uncover: AnyTransition {
        .modifier(active: Uncover(shown: 0), identity: Uncover(shown: 1))
    }
}

extension View {
    /// Its texts, icons and bars travel together when something over it grows or shrinks
    /// (2026-12-23). SwiftUI animates each piece's place on its own: a text that changed, or a row
    /// just built, was drawn at once where it would end, over what was still on its way there.
    /// For whatever sits under a part of the screen whose height animates. Its words change at once:
    /// one text fading into another reads as a blur. A figure that rolls says so on its own.
    func movesAsOne() -> some View { contentTransition(.identity).geometryGroup() }
}

private struct Uncover: ViewModifier, Animatable {
    /// How much shows: 0 none, 1 all of it.
    var shown: CGFloat
    nonisolated var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }

    func body(content: Content) -> some View {
        // Soft only while it moves: at rest every line is whole.
        let edge = min((1 - shown) * Theme.Motion.uncoverEdgeIn, 1)
        let fade = LinearGradient(colors: [.black, .black.opacity(1 - edge)], startPoint: .top, endPoint: .bottom)
        return content.mask {
            GeometryReader { proxy in
                VStack(spacing: Theme.Space.none) {
                    Color.black
                    fade.frame(height: Theme.Space.xxxl)
                }
                .offset(y: -proxy.size.height * (1 - shown))
            }
        }
    }
}


// The «+» beside the tabs (`RootView`, owner 2026-11-14): a circle as tall as the tab bar.
extension Theme.Size {
}


extension Theme.Space {
}

// The boleto (`MonthCodeView`).
extension Theme.Size {
    /// Scaled. Height of the boleto's cells: what a day may spend (34 until 2026-12-22, H3).
    static let monthCode: CGFloat = 44
    /// How far a finger may drift while it holds the boleto before the hold fails and the swipe
    /// is the carousel's.
    static let scrubSlop: CGFloat = 8
    /// How much more sideways than vertical a finger must go for a sideways pan to begin: 1.3
    /// for a row's «Borrar»; just more sideways than vertical to turn the carousel's page.
    static let sidewaysRatio: CGFloat = 1.3
    static let pageSwipeRatio: CGFloat = 1
    /// A quick sideways flick turns the page even if short.
    static let pageSwipeVelocity: CGFloat = 300
    /// A swipe turns the carousel's page once it went this far sideways.
    static let pageSwipeDistance: CGFloat = 36
    /// Past the first or the last page the pages follow the finger at this fraction, like the
    /// edge of any iOS scroll.
    static let pageEdgeResistance: CGFloat = 0.3
    /// The tick over a day past its limit, only with «Diferenciar sin color».
    static let monthCodeTick: CGFloat = 3
    /// Room the carousel leaves over its top for the boleto's day card, which rises over the
    /// line above it.
    static let monthCodeCardRoom: CGFloat = 140
    /// How far the day card's shadow spreads.
    static let monthCodeGlow: CGFloat = 6
    /// Width of the card a day opens while the finger is on it: wide enough for the day and its
    /// amount on one line and its sentence on the next, so the card is two lines tall and stays
    /// under the hero's figure (2026-11-11; it was 210 and four lines, over the figure).
    static let monthCodeCard: CGFloat = 300
}

extension Theme.Opacity {
    /// 0.22: the other days while one is picked.
    static let codeBarAside: Double = 0.22
}

extension Theme.Motion {
    /// How long a finger rests on the boleto before sliding reads the days; a quicker swipe goes
    /// to the calendar.
    static let scrubHold: Double = 0.25
    /// Today's cell breathes, like a cursor waiting: this many times, each half this long, then
    /// it rests at full (`breathes`).
    static let todayBreaths = 3
    static let todayBreathSeconds: Double = 0.8
    /// The boleto's entrance (`Entrance.code`: 0.1 s late, 0.3 s long) is over before today
    /// starts breathing.
    static let todayBreathAfter: Double = 0.5
}
