import SwiftUI

/// Only shown for a new personal photo, before any scene or word is saved.
struct PreviousSightingsView: View {
    let sightings: [PreviousSighting]
    @State private var expanded = false

    var body: some View {
        if let first = sightings.first {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("又遇见了", tableName: "PhotoLearning")
                    .font(.subheadline.bold()).foregroundStyle(Theme.brand)
                row(first)
                if sightings.count > 1 {
                    DisclosureGroup(isExpanded: $expanded) {
                        ForEach(sightings.dropFirst()) { item in row(item).padding(.vertical, 4) }
                    } label: {
                        Text("还有 \(sightings.count - 1) 个", tableName: "PhotoLearning")
                            .font(.subheadline)
                    }
                }
            }
            .card(padding: Spacing.sm)
        }
    }

    private func row(_ sighting: PreviousSighting) -> some View {
        HStack(spacing: Spacing.sm) {
            ScanThumbnail(scan: sighting.firstPhoto)
                .frame(width: 54, height: 54)
                .clipShape(.rect(cornerRadius: Radius.small))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(sighting.word.word).font(.headline)
                HStack(spacing: 4) {
                    Text("初见", tableName: "PhotoLearning")
                    Text(sighting.firstPhoto.createdAt, format: .dateTime.year().month().day())
                }
                .font(.caption).foregroundStyle(.secondary)
                let scan = sighting.firstPhoto
                Text([scan.displayTitle, scan.neighborhood].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
