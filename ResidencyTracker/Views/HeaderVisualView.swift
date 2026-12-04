import SwiftUI

struct HeaderVisualView: View {
    let status: String
    let lastSync: Date?
    let isRecording: Bool
    let onPing: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(isRecording ? "GPS TRACKER ACTIVE" : "SYNCED FROM IPHONE")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.9))
                Text(status)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                if let last = lastSync {
                    Text("Last: \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            Spacer(minLength: 12)
            if isRecording {
                Button(action: onPing) {
                    Image(systemName: "location.fill")
                        .padding(10)
                        .background(.white.opacity(0.2))
                        .clipShape(Circle())
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Refresh Location")
            }
        }
        .padding(25)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .bottomLeading)
        // Darker than system blue so white text keeps at least 4.5:1 contrast.
        .background(
            LinearGradient(colors: [Color(red: 0.1, green: 0.35, blue: 0.8), Color(red: 0.3, green: 0.2, blue: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .padding(.horizontal)
        .shadow(color: .blue.opacity(0.25), radius: 15, x: 0, y: 8)
    }
}

/// Explains what's stopping days from being recorded, with a button that fixes it.
struct TrackingHealthBanner: View {
    let issues: [TrackingIssue]
    let onRequestPermission: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(issues) { issue in
                VStack(alignment: .leading, spacing: 4) {
                    Label(issue.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text(issue.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if issues.contains(where: \.canRequestInApp) {
                Button("Allow Location Access", action: onRequestPermission)
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal)
    }
}

/// Header row that expands and collapses a dashboard section.
struct DisclosureHeader: View {
    let title: String
    let systemImage: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.spring()) { isExpanded.toggle() }
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.system(.headline, design: .rounded))
                Spacer()
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .padding(.horizontal)
    }
}
