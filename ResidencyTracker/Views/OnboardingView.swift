import SwiftUI

/// Explains why the app needs "Always" location access before the system prompt appears.
struct OnboardingView: View {
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "map.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.blue)
                    .accessibilityHidden(true)

                Text("Track Your Residency Days")
                    .font(.largeTitle.bold())

                feature(
                    "location.fill",
                    title: "Location, Always",
                    text: "The app records which state or country you're in once a day, even when it isn't open. When iOS asks, allow location access, then choose \"Change to Always Allow\" when offered."
                )
                feature(
                    "scope",
                    title: "Precise Location",
                    text: "Keep Precise Location on. Approximate locations can be several miles off, too coarse to tell which side of a border you're on."
                )
                feature(
                    "bell.badge.fill",
                    title: "Threshold Alerts",
                    text: "Get a notification as you approach a location's day limit. You can turn this off in Report Profile."
                )
                feature(
                    "lock.shield.fill",
                    title: "Private by Design",
                    text: "Your entries stay on your devices and in your own iCloud account."
                )

                Button(action: onContinue) {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
        }
        .interactiveDismissDisabled()
    }

    private func feature(_ systemImage: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.blue)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
