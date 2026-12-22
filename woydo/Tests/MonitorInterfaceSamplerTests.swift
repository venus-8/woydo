import Foundation
import Testing
@testable import woydo

struct MonitorInterfaceSamplerTests {
    @Test func firstSampleAndMissingCountersDoNotCreateRates() {
        var sampler = MonitorInterfaceSampler()
        let start = Date(timeIntervalSince1970: 1_000)

        sampler.update(entry: entry(rx: 1_000, tx: 2_000), now: start)
        #expect(sampler.history.isEmpty)
        #expect(sampler.current == nil)

        sampler.update(entry: nil, now: start.addingTimeInterval(3))
        sampler.update(entry: entry(rx: 1_300, tx: 2_600), now: start.addingTimeInterval(6))
        #expect(sampler.history.isEmpty)
        #expect(sampler.current == nil)

        sampler.update(entry: entry(rx: 1_600, tx: 2_900), now: start.addingTimeInterval(9))
        #expect(sampler.history == [MonitorTrafficPoint(rx: 100, tx: 100)])
        #expect(sampler.current == MonitorTrafficPoint(rx: 100, tx: 100))
    }

    @Test func staleAndResetCountersClearCurrentRateButKeepHistory() {
        var sampler = MonitorInterfaceSampler()
        let start = Date(timeIntervalSince1970: 1_000)
        sampler.update(entry: entry(rx: 0, tx: 0), now: start)
        sampler.update(entry: entry(rx: 300, tx: 600), now: start.addingTimeInterval(3))
        #expect(sampler.current == MonitorTrafficPoint(rx: 100, tx: 200))

        sampler.update(entry: entry(rx: 600, tx: 900), now: start.addingTimeInterval(15))
        #expect(sampler.current == nil)
        #expect(sampler.history.count == 1)

        sampler.update(entry: entry(rx: 10, tx: 20), now: start.addingTimeInterval(18))
        #expect(sampler.current == nil)
        #expect(sampler.history.count == 1)
    }

    @Test func ratesAreIndependentPerInterface() {
        var wan = MonitorInterfaceSampler()
        var bridge = MonitorInterfaceSampler()
        let start = Date(timeIntervalSince1970: 1_000)
        wan.update(entry: entry(rx: 0, tx: 0), now: start)
        bridge.update(entry: entry(rx: 10_000, tx: 30_000), now: start)

        wan.update(entry: entry(rx: 300, tx: 600), now: start.addingTimeInterval(3))
        bridge.update(entry: entry(rx: 10_600, tx: 30_900), now: start.addingTimeInterval(3))

        #expect(wan.history == [MonitorTrafficPoint(rx: 100, tx: 200)])
        #expect(bridge.history == [MonitorTrafficPoint(rx: 200, tx: 300)])
    }

    @Test func historyIsBoundedAndResetDropsPreviousCounter() {
        var sampler = MonitorInterfaceSampler()
        let start = Date(timeIntervalSince1970: 1_000)
        sampler.update(entry: entry(rx: 0, tx: 0), now: start)
        for sample in 1...61 {
            sampler.update(entry: entry(rx: Int64(sample * 30), tx: Int64(sample * 60)), now: start.addingTimeInterval(Double(sample * 3)))
        }
        #expect(sampler.history.count == 60)

        sampler.reset()
        #expect(sampler.history.isEmpty)
        sampler.update(entry: entry(rx: 10_000, tx: 20_000), now: start.addingTimeInterval(200))
        #expect(sampler.history.isEmpty)
    }

    private func entry(rx: Int64, tx: Int64) -> DeviceCounters.Entry {
        DeviceCounters.Entry(statistics: DeviceCounters(rxBytes: rx, txBytes: tx))
    }
}
