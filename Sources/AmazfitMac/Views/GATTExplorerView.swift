import SwiftUI

struct GATTExplorerView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @State private var searchText: String = ""

    private var filteredServices: [GATTServiceInfo] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return bluetooth.gattServices }
        return bluetooth.gattServices.compactMap { svc in
            let svcMatches = svc.uuid.lowercased().contains(q) || svc.friendlyName.lowercased().contains(q)
            if svcMatches { return svc }
            let chars = svc.characteristics.filter {
                $0.uuid.lowercased().contains(q) || $0.friendlyName.lowercased().contains(q)
            }
            if chars.isEmpty { return nil }
            var copy = svc
            copy.characteristics = chars
            return copy
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("GATT Service Explorer")
                        .font(.title2.weight(.semibold))
                    Text("Live inspector for every Bluetooth service and characteristic on your watch")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("Filter UUID or name…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
            .padding(20)

            Divider()

            if bluetooth.gattServices.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 40))
                        .foregroundStyle(.tertiary)
                    Text("Connect your Amazfit watch to inspect live GATT services.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(filteredServices) { svc in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(svc.friendlyName)
                                        .font(.headline)
                                    Text(svc.uuid)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(svc.characteristics.count) char(s)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }

                                ForEach(svc.characteristics) { ch in
                                    GATTCharacteristicRow(serviceUUID: svc.uuid, ch: ch)
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                            )
                        }
                    }
                    .padding(20)
                }
            }
        }
    }
}

private struct GATTCharacteristicRow: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    let serviceUUID: String
    let ch: GATTCharacteristicInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(ch.friendlyName)
                    .font(.subheadline.weight(.medium))
                if ch.requiresAuth {
                    StatusPill(text: "Auth Locked", color: .orange)
                }
                Spacer()
                ForEach(ch.properties, id: \.self) { prop in
                    Text(prop)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(Color.accentColor)
                }
                if ch.properties.contains("R") {
                    Button("Read") {
                        bluetooth.readCharacteristic(serviceUUID: serviceUUID, charUUID: ch.uuid)
                    }
                    .controlSize(.mini)
                }
                if ch.properties.contains("N") || ch.properties.contains("I") {
                    Button(ch.isNotifying ? "Stop" : "Notify") {
                        bluetooth.toggleNotify(serviceUUID: serviceUUID, charUUID: ch.uuid)
                    }
                    .controlSize(.mini)
                    .tint(ch.isNotifying ? Color.green : Color.accentColor)
                }
            }

            HStack(spacing: 12) {
                Text(ch.uuid)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if let err = ch.lastError {
                    Text("Error: \(err)")
                        .font(.caption2)
                        .foregroundStyle(.red)
                } else if let text = ch.lastValueText {
                    Text(text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                }
                if let hex = ch.lastValueHex {
                    Text(hex)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer()
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
    }
}
