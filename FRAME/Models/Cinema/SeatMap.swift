import Foundation

/// The virtual auditorium's seats. This is FRAME's own room, not a real theater's: every seat is
/// the viewer's to choose, so seats have no price and no availability.
struct SeatMap: Equatable, Sendable {
    /// Front row (nearest the screen) first.
    let rows: [SeatRow]
    /// Grid width, including aisle columns.
    let columnCount: Int

    var seats: [Seat] { rows.flatMap(\.seats) }

    func seat(_ id: Seat.ID) -> Seat? {
        for row in rows {
            if let seat = row.seats.first(where: { $0.id == id }) { return seat }
        }
        return nil
    }
}

struct SeatRow: Equatable, Sendable, Identifiable {
    var id: String { label }
    /// "A" is the front row.
    let label: String
    let index: Int
    let seats: [Seat]
}

struct Seat: Identifiable, Hashable, Sendable {
    /// "F7": row label plus seat number.
    var id: String { "\(row)\(number)" }
    let row: String
    let number: Int
    /// Row position, 0 at the front.
    let rowIndex: Int
    /// Grid column; aisles are columns with no seat.
    let column: Int
    let kind: Kind

    enum Kind: String, Hashable, Sendable, CaseIterable {
        case standard
        case premium
        /// A space for a guest using a wheelchair.
        case wheelchair
        /// A seat for the companion of a guest in a wheelchair space.
        case companion

        var label: String {
            switch self {
            case .standard: "Standard"
            case .premium: "Premium"
            case .wheelchair: "Wheelchair space"
            case .companion: "Companion seat"
            }
        }
    }

    var displayName: String { "Row \(row), Seat \(number)" }
}

/// The virtual auditorium's layout.
///
/// - Twelve rows, A (front) to L, in three sections split by two aisles.
/// - Wheelchair spaces, each with a companion seat, sit on the aisle in row F.
/// - Premium seats fill the center of rows H–J.
enum AuditoriumLayout {
    static let rowLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]

    /// Grid: left section 0–3, aisle 4, center 5–16, aisle 17, right section 18–21.
    static let columnCount = 22
    static let leftColumns = Array(0...3)
    static let centerColumns = Array(5...16)
    static let rightColumns = Array(18...21)
    static let wheelchairRow = 5
    static let premiumRows = 7...9

    static let map: SeatMap = {
        let rows = rowLabels.enumerated().map { rowIndex, label in
            // The two front rows have a narrower center section.
            let center = rowIndex < 2 ? Array(6...15) : centerColumns
            let seats = (leftColumns + center + rightColumns).enumerated().map { index, column in
                Seat(row: label, number: index + 1, rowIndex: rowIndex, column: column, kind: kind(row: rowIndex, column: column))
            }
            return SeatRow(label: label, index: rowIndex, seats: seats)
        }
        return SeatMap(rows: rows, columnCount: columnCount)
    }()

    /// Seats near the center of the front, middle and back, named for people.
    static func quickPicks(in map: SeatMap) -> [(id: Seat.ID, name: String)] {
        let center = Double(columnCount - 1) / 2
        let picks: [(row: Int, name: String)] = [(2, "Front"), (6, "Middle"), (10, "Back")]
        return picks.compactMap { pick in
            let row = map.rows.first { $0.index == pick.row }?.seats ?? []
            let seat = row.min { abs(Double($0.column) - center) < abs(Double($1.column) - center) }
            return seat.map { ($0.id, pick.name) }
        }
    }

    private static func kind(row: Int, column: Int) -> Seat.Kind {
        if row == wheelchairRow {
            // Wheelchair spaces on the aisle, each with a companion seat beside it.
            switch column {
            case 3, 18: return .wheelchair
            case 2, 19: return .companion
            default: break
            }
        }
        if premiumRows.contains(row), centerColumns.contains(column) { return .premium }
        return .standard
    }
}
