import SwiftUI

struct ProfileView: View {
    @Binding var isExpanded: Bool
    @Binding var userName: String
    @Binding var userLocation: String
    let isRecordingDevice: Bool

    @AppStorage(ThresholdAlertManager.enabledKey) private var alertsEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            DisclosureHeader(title: "Report Profile", systemImage: "person.badge.plus", isExpanded: $isExpanded)
            if isExpanded {
                VStack(spacing: 12) {
                    TextField("Full Name", text: $userName)
                        .textFieldStyle(.roundedBorder)
                    TextField("City, State", text: $userLocation)
                        .textFieldStyle(.roundedBorder)
                    if isRecordingDevice {
                        Toggle("Threshold Alerts", isOn: $alertsEnabled)
                            .onChange(of: alertsEnabled) { _, enabled in
                                if enabled {
                                    Task { await ThresholdAlertManager.shared.requestAuthorization() }
                                }
                            }
                        Text("Notifies you 30, 14 and 7 days before reaching a location's day threshold, and when you reach it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
