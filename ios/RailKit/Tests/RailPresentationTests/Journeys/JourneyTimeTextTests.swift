import RailCore
import RailPresentation
import Testing

struct JourneyTimeTextTests {
    @Test func civilHoursPreserveServiceTime() {
        for (raw, clock, day) in [
            ("23:59", "23:59", 0), ("24:00", "00:00", 1), ("24:53", "00:53", 1),
            ("29:25", "05:25", 1), ("34:00", "10:00", 1), ("48:05", "00:05", 2),
            ("1:30+1", "01:30", 1), ("25:05+1", "01:05", 2), ("9:05", "9:05", 0)
        ] {
            let display = JourneyTimeText(raw)
            #expect(display.clock == clock)
            #expect(display.dayOffset == day)
            let restored = JourneyTimeText.edited(clock, onDay: day)
            #expect(Dates.parseTimeToMinutes(restored) == Dates.parseTimeToMinutes(raw))
        }
    }

    @Test func compactAndEditing() {
        #expect(JourneyTimeText.compact("24:53:11") == "00:53:11 (+1)")
        #expect(JourneyTimeText.compact("50:45") == "02:45 (+2)")
        #expect(JourneyTimeText.compact("24:60") == "24:60")
        #expect(JourneyTimeText.compact("レ") == "レ")
        #expect(JourneyTimeText.edited("10:03", onDay: 1) == "34:03")
        #expect(JourneyTimeText.edited("00:03", onDay: 1) == "24:03")
        #expect(JourneyTimeText.edited("25:05", onDay: 1) == "25:05")
        #expect(JourneyTimeText.edited("1:05+0", onDay: 1) == "1:05+0")
        #expect(JourneyTimeText.edited("00:", onDay: 1) == "00:")
    }
}
