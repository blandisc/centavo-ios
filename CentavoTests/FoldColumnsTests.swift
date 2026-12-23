import Testing
@testable import Centavo

/// Where the open iPhone Duo splits in two (D1, 2026-12-23).
@Suite struct FoldColumnsTests {
    @Test func splitsAtTheFoldCountingTheSidesKeptClear() {
        // 871 wide with the bar's 80 on the right: the fold is at 475.5 of the whole 951.
        let open = FoldMeasure(width: 871, leading: 0, trailing: 80)
        #expect(FoldColumns.split(open, isRegular: true) == 476)
    }

    @Test func oneColumnStandingUpOrOnAnyOtherIPhone() {
        #expect(FoldColumns.split(FoldMeasure(width: 669, leading: 0, trailing: 0), isRegular: true) == nil)
        // A Pro Max lying down is as wide, but short.
        #expect(FoldColumns.split(FoldMeasure(width: 832, leading: 62, trailing: 62), isRegular: false) == nil)
    }
}
