import ActivityKit
import SwiftUI
import WidgetKit

private struct LumaLaunchView: View {
    let appearance: WidgetAppearance

    private var palette: LumaPalette {
        LumaPalette(rawValue: UserDefaults(suiteName: WidgetSnapshotStore.suiteName)?.string(forKey: "luma.palette") ?? "aurora") ?? .aurora
    }
    var body: some View {
        VStack(spacing: 2) {
            LumaGalaxy(palette: palette, phase: .listening).frame(width: 92, height: 70)
            Text("Luma").font(.headline.weight(.semibold))
            Text("Assistant vocal").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetTypography(appearance)
        .containerBackground(for: .widget) { WidgetAppearanceSurface(appearance: appearance) }
        .widgetURL(WidgetDestination.luma.url)
    }
}

struct LumaLaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LumaLaunchWidget", provider: SnapshotProvider(tile: .today)) { entry in
            LumaLaunchView(appearance: entry.snapshot?.widgetAppearance ?? WidgetAppearance())
        }
            .configurationDisplayName("Luma")
            .description("Ouvre l’assistante vocale Lumaris.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LumaLiveActivity: Widget {
    private let stopURL = URL(string: "lumaris://luma/stop")!
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumaActivityAttributes.self) { context in
            LumaGalaxy(palette: LumaPalette(rawValue: context.attributes.palette) ?? .aurora, phase: context.state.phase)
                .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 54)
                .padding(.horizontal, 12)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(stopURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LumaGalaxy(palette: LumaPalette(rawValue: context.attributes.palette) ?? .aurora, phase: context.state.phase)
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .scaleEffect(1.35)
                        .clipped()
                }
            } compactLeading: {
                LumaGalaxy(palette: LumaPalette(rawValue: context.attributes.palette) ?? .aurora, phase: context.state.phase)
                    .frame(width: 25, height: 22)
            } compactTrailing: {
                EmptyView()
            } minimal: {
                LumaGalaxy(palette: LumaPalette(rawValue: context.attributes.palette) ?? .aurora, phase: context.state.phase)
                    .frame(width: 24, height: 24)
            }
            .widgetURL(stopURL)
            .keylineTint(.clear)
        }
    }
}
