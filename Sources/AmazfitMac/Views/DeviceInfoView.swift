import SwiftUI
import AppKit

struct DeviceInfoView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @State private var copiedLabel: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Device Information")
                            .font(.title2.weight(.semibold))
                        Text("Hardware, firmware, and Bluetooth LE identity reported by your watch")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let copied = copiedLabel {
                        Label("Copied \(copied)", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }

                infoSection(title: "Identity", rows: [
                    ("Model Name", bluetooth.deviceInfo.modelName),
                    ("CoreBluetooth UUID", bluetooth.deviceInfo.peripheralID.isEmpty ? "—" : bluetooth.deviceInfo.peripheralID),
                    ("Serial Number (2A25)", bluetooth.deviceInfo.serialNumber ?? "—"),
                    ("System ID (2A23)", bluetooth.deviceInfo.systemID ?? "—"),
                    ("Adv Address Tail", bluetooth.deviceInfo.decodedAddress ?? "—")
                ])

                infoSection(title: "Firmware & Hardware", rows: [
                    ("Software / Firmware (2A28)", bluetooth.deviceInfo.softwareRevision ?? "—"),
                    ("Hardware Revision (2A27)", bluetooth.deviceInfo.hardwareRevision ?? "—"),
                    ("Vendor ID (PnP 2A50)", bluetooth.deviceInfo.vendorID ?? "—"),
                    ("Product ID (PnP 2A50)", bluetooth.deviceInfo.productID ?? "—"),
                    ("Product Version", bluetooth.deviceInfo.productVersion ?? "—"),
                    ("Raw PnP ID", bluetooth.deviceInfo.pnpIDHex ?? "—")
                ])

                infoSection(title: "Bluetooth Diagnostics", rows: [
                    ("Battery Level (2A19)", bluetooth.batteryLevel.map { "\($0)%" } ?? "—"),
                    ("Alert Notification (2A46)", bluetooth.deviceInfo.alertNotificationByte ?? "—"),
                    ("Huami Auth Read (FEDE)", bluetooth.deviceInfo.huamiFedeHex ?? "—"),
                    ("MTU (Write w/ Response)", bluetooth.deviceInfo.mtuWithResponse.map { "\($0) bytes" } ?? "—"),
                    ("MTU (Write w/o Response)", bluetooth.deviceInfo.mtuWithoutResponse.map { "\($0) bytes" } ?? "—"),
                    ("Manufacturer Data", bluetooth.deviceInfo.manufacturerDataHex.map { "0x\($0)" } ?? "—")
                ])
            }
            .padding(24)
        }
    }

    private func infoSection(title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                if idx > 0 {
                    Divider().padding(.leading, 16)
                }
                HStack(spacing: 12) {
                    Text(row.0)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 210, alignment: .leading)
                    Text(row.1)
                        .font(.system(.subheadline, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if row.1 != "—" {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(row.1, forType: .string)
                            copiedLabel = row.0
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedLabel = nil }
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("Copy \(row.0)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        )
    }
}
