#if DEBUG
import SwiftUI

private struct DevelopmentProfile: Decodable {
    let expirationDate: Date

    enum CodingKeys: String, CodingKey {
        case expirationDate = "ExpirationDate"
    }

    static func expiration(in bundle: Bundle) -> Date? {
        // The signed profile wraps an XML property list in binary data.
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex)
        else { return nil }

        let xml = data[start.lowerBound..<end.upperBound]
        return try? PropertyListDecoder().decode(Self.self, from: xml).expirationDate
    }
}

struct BuildExpirySection: View {
    private static let expiry = DevelopmentProfile.expiration(in: .main)

    var body: some View {
        Section("Build Expiry") {
            if let expiry = Self.expiry {
                TimelineView(.everyMinute) { context in
                    let remaining = expiry.timeIntervalSince(context.date)
                    VStack(alignment: .leading, spacing: 8) {
                        if remaining > 0 {
                            LabeledContent("Time remaining") {
                                Text(remaining < 60 ? "Less than a minute" :
                                    Duration.seconds(remaining).formatted(.units(
                                        allowed: [.days, .hours, .minutes],
                                        width: .wide, maximumUnitCount: 2,
                                        fractionalPart: .hide(rounded: .down)
                                    )))
                            }
                        }
                        LabeledContent("Expires", value: expiry.formatted(date: .abbreviated, time: .shortened))
                        if remaining < 86_400 {
                            Label(remaining <= 0 ? "Build expired. Reinstall from Xcode." :
                                "Less than 24 hours left. Reinstall from Xcode before this build expires.",
                                systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            } else {
                Text("No provisioning profile date available.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
#endif
