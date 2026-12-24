import Testing

@testable import coffee

struct CoffeeTests {
    @Test(arguments: [
        ("45", 2700), ("45m", 2700), ("2h", 7200), ("1h30m", 5400), ("1h 30", 5400), (" 2H ", 7200),
    ])
    func readsADuration(_ text: String, _ seconds: Int) {
        #expect(Caffeine.seconds(in: text) == seconds)
    }

    @Test(arguments: ["", "0", "0h0m", "soon", "30s", "-5", "m", "99999"])
    func refusesAnythingElse(_ text: String) {
        #expect(Caffeine.seconds(in: text) == nil)
    }
}
