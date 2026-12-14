import SwiftUI

/// Reads stored, authorized connections and the same band state the device screen shows.
enum MeminaMoreStatus {
    static func device(_ status: MeminaBandStatus) -> String {
        guard status.connected else { return String(memina: "Not connected") }
        guard let percent = status.batteryPercent, (0...100).contains(percent) else { return String(memina: "Connected") }
        return String(memina: "Connected, \(percent)% battery")
    }

    static func connections(_ connection: MeminaCalendarConnection) -> String {
        let names = MeminaCalendarProvider.allCases.filter { connection.isConnected($0) }.map(\.title)
        return names.isEmpty ? String(memina: "No apps connected") : names.joined(separator: ", ")
    }
}
