// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// The picture riders post after a ride (1080 × 1350, fits WhatsApp and the Instagram feed).
/// Fixed sizes on purpose: it's an image, not a screen. No heart rate – that stays with the rider.
struct ShareCard: View {
    let ride: Ride
    static let size = CGSize(width: 360, height: 450)

    /// The most valuable medal of the ride.
    private var medal: Achievement? {
        let order: [Achievement.Tier] = [.bronze, .silver, .gold, .lime]
        return Achievements.all.filter { ride.badges?.contains($0.id) == true }
            .max { order.firstIndex(of: $0.tier)! < order.firstIndex(of: $1.tier)! }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RiderMark().frame(width: 34, height: 34)
                Text(verbatim: "UPCYCLE").font(UC.display(24)).tracking(1).foregroundStyle(UC.ink)
                Spacer()
                Text(ride.date, format: .dateTime.day().month(.abbreviated).year())
                    .font(UC.display(17, .semibold)).foregroundStyle(UC.inkMuted)
            }
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(medal.map { $0.name } ?? ride.name).font(UC.display(26, .bold)).foregroundStyle(UC.lime)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    if medal != nil {
                        Text(ride.name).font(UC.display(17, .semibold)).foregroundStyle(UC.inkMuted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let medal {
                    Image("Badges/badge-\(medal.id)").resizable().frame(width: 124, height: 124)
                } else {
                    UCIcon(name: ride.kind.icon, size: 84).foregroundStyle(UC.lime)
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Units.distanceText(ride.distanceKm)).font(UC.display(112)).foregroundStyle(UC.ink)
                Text(verbatim: Units.distanceUnit).font(UC.display(40, .bold)).foregroundStyle(UC.lime)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            HStack(alignment: .top, spacing: 12) {
                stat(ProgramRunner.format(ride.duration), "Zeit")
                switch ride.kind {
                case .treadmill: stat(Units.paceText(ride.avgSpeed), LocalizedStringKey("Ø \(Units.paceUnit)"))
                case .rower: stat(MachineMath.splitText(speedKmh: ride.avgSpeed), "Ø /500 m")
                default: stat("\(ride.avgWatts)", "Ø Watt")
                }
                stat("\(Int(ride.kcal))", "kcal")
            }
            Text(verbatim: "getupcycle.de").font(UC.display(17, .semibold)).foregroundStyle(UC.inkMuted)
                .padding(.top, 18)
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            ZStack {
                UC.ground
                RadialGradient(colors: [UC.lime.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 380)
                PowerCurve(watts: RideDetailView.downsample(ride.samples, to: 90).map(\.watts))
                    .fill(LinearGradient(colors: [UC.lime.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 230).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(UC.display(36, .bold)).foregroundStyle(UC.ink)
            Text(label).textCase(.uppercase).font(UC.display(14, .semibold)).tracking(1).foregroundStyle(UC.inkMuted)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @MainActor static func png(_ ride: Ride) -> Data? {
        let full = ride.samples.isEmpty ? RideStore.load(ride.id) ?? ride : ride
        let renderer = ImageRenderer(content: ShareCard(ride: full))
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage?.pngData()
    }
}

/// The ride's power as a filled hill, lightly smoothed.
private struct PowerCurve: Shape {
    let watts: [Int]

    func path(in rect: CGRect) -> Path {
        let v = watts.indices.map { i in
            let near = watts[max(0, i - 2)...min(watts.count - 1, i + 2)]
            return Double(near.reduce(0, +)) / Double(near.count)
        }
        guard let top = v.max(), top > 0, v.count > 1 else { return Path() }
        return Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            for (i, w) in v.enumerated() {
                p.addLine(to: CGPoint(x: rect.minX + rect.width * Double(i) / Double(v.count - 1),
                                      y: rect.maxY - rect.height * w / top))
            }
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// `ShareCard` for the share sheet; drawn only when somebody actually shares it.
struct RideImage: Transferable {
    let ride: Ride

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            guard let data = await ShareCard.png(item.ride) else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        .suggestedFileName("Upcycle.png")
    }
}

/// "Bild teilen", as a menu entry or as the summary's button.
struct ShareImageLink<Content: View>: View {
    let ride: Ride
    @ViewBuilder let label: Content

    var body: some View {
        ShareLink(item: RideImage(ride: ride), preview: SharePreview(ride.name, image: RideImage(ride: ride))) { label }
    }
}
