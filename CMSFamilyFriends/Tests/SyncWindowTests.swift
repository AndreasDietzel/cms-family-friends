import XCTest
@testable import CMSFamilyFriends

final class SyncWindowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testFirstSyncBackfillsWholeYear() {
        XCTAssertEqual(SyncWindow(lastSync: nil, needsBackfill: true, now: now).daysPast, 366)
        XCTAssertEqual(SyncWindow(lastSync: nil, needsBackfill: false, now: now).daysPast, 90)
    }

    func testFollowUpSyncStaysSmall() {
        let hourAgo = now.addingTimeInterval(-3600)
        XCTAssertEqual(SyncWindow(lastSync: hourAgo, needsBackfill: true, now: now).daysPast, 1)
        XCTAssertEqual(SyncWindow(lastSync: .distantPast, needsBackfill: false, now: now).daysPast, 90)
    }

    func testIdCutoffCoversFetchWindow() {
        for window in [SyncWindow(lastSync: nil, needsBackfill: true, now: now),
                       SyncWindow(lastSync: now, needsBackfill: false, now: now)] {
            XCTAssertLessThan(window.idCutoffDate, now.addingTimeInterval(-Double(window.daysPast) * 86400))
        }
    }

    func testRetentionCoversYearlyCount() throws {
        let yearAgo = try XCTUnwrap(Calendar.current.date(byAdding: .year, value: -1, to: now))
        XCTAssertLessThan(now.addingTimeInterval(-Double(SyncWindow.retentionDays) * 86400), yearAgo)
        XCTAssertGreaterThan(SyncWindow.retentionDays, SyncWindow.historyDays)
        XCTAssertGreaterThan(SyncWindow.rowLimit(daysPast: 366), SyncWindow.rowLimit(daysPast: 90))
    }
}
