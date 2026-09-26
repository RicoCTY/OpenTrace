import SwiftUI
import WTCore
import WTDesignSystem

struct HomeScreen: View {
    var plans: [Itinerary]
    var weatherText: String
    var explored: Double
    var onOpenPlan: () -> Void
    var onExplore: () -> Void
    var onRoutes: () -> Void
    var onAccount: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var calendar: Calendar { Calendar.current }
    private var upcoming: [Itinerary] {
        let today = calendar.startOfDay(for: Date())
        return plans
            .filter { calendar.startOfDay(for: $0.createdAt) >= today }
            .sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header.rise(shown: shown, index: 0, reduceMotion: reduceMotion)
                placeAndSearch.rise(shown: shown, index: 1, reduceMotion: reduceMotion)
                shortcuts.rise(shown: shown, index: 2, reduceMotion: reduceMotion)
                forYou.rise(shown: shown, index: 3, reduceMotion: reduceMotion)
                banner.rise(shown: shown, index: 4, reduceMotion: reduceMotion)
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.background)
        .onAppear { shown = true }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("Walk")
                        .font(.title.bold())
                        .foregroundStyle(Theme.textPrimary)
                    Circle()
                        .fill(Color(hex: 0xB6F25C))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text("WALK HONG KONG")
                    .font(.caption2.weight(.semibold))
                    .tracking(1.1)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 8)
            iconButton("bell", label: "Account", showsDot: !upcoming.isEmpty, action: onAccount)
            iconButton("bookmark", label: "Routes", showsDot: false, action: onRoutes)
            Button(action: onAccount) {
                Image(systemName: "person.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel("Account")
        }
        .padding(.horizontal, 20)
    }

    private var placeAndSearch: some View {
        ZStack(alignment: .bottom) {
            placeCard
                .padding(.bottom, 28)
            searchBar
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 20)
    }

    private var placeCard: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: 0x16324F), Color(hex: 0x1A5CFF), Color(hex: 0x7AA2FF)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 8) {
                Text("Current place")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
                HStack(spacing: 4) {
                    Text("Central · Hong Kong")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                Text("\(Int((explored * 100).rounded()))% walked · \(weatherText)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(18)
            .padding(.trailing, 72)

            HStack {
                Spacer()
                Button(action: onOpenPlan) {
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 52, height: 52)
                        .background(Color(hex: 0xB6F25C), in: Circle())
                }
                .buttonStyle(SoftPress())
                .accessibilityLabel("Plan a walk")
                .padding(.trailing, 16)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .padding(.bottom, 18)
        }
        .frame(height: 156)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onTapGesture(perform: onExplore)
        .accessibilityElement(children: .contain)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Button(action: onExplore) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.textSecondary)
                    Text("Where to walk")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.surfaceElevated, in: Capsule())
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel("Search where to walk")

            Button(action: onOpenPlan) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(.black, in: Circle())
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel("Plan filters")
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
    }

    private var shortcuts: some View {
        HStack(spacing: 8) {
            shortcut("Explore", image: "IconExplore", action: onExplore)
            shortcut("Plan", image: "IconPlan", action: onOpenPlan)
            shortcut("Routes", image: "IconRoutes", action: onRoutes)
            shortcut("Walk", image: "IconWalk", action: onExplore)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private var forYou: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("For you")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onRoutes) {
                    HStack(spacing: 2) {
                        Text("View all")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if let plan = upcoming.first {
                        walkCard(
                            place: "Today",
                            title: plan.title,
                            line: plan.summary,
                            meta: "\(plan.durationMin) min",
                            colors: [Color(hex: 0x1A5CFF), Color(hex: 0x7EC8FF)],
                            action: onOpenPlan
                        )
                    }
                    walkCard(
                        place: "Central · Hong Kong",
                        title: "Harbour loop",
                        line: "Colour the blocks along the water.",
                        meta: "2h · Walk",
                        colors: [Color(hex: 0x0E7490), Color(hex: 0x5EEAD4)],
                        action: onExplore
                    )
                    walkCard(
                        place: "Hong Kong",
                        title: "A shared route",
                        line: "Follow a walk someone already published.",
                        meta: "Routes",
                        colors: [Color(hex: 0x1D4ED8), Color(hex: 0x93C5FD)],
                        action: onRoutes
                    )
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var banner: some View {
        Button(action: onExplore) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("A city worth crossing")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    Text("Hong Kong is wide.\nGo walk it.")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 12)
                Image(systemName: "arrow.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x0F2744), Color(hex: 0x1A5CFF)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
        }
        .buttonStyle(SoftPress())
        .padding(.horizontal, 20)
        .accessibilityLabel("Hong Kong is wide. Go walk it.")
    }

    private func shortcut(_ title: String, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(image, bundle: .main)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .background(Theme.surfaceElevated, in: Capsule())
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel(title)
    }

    private func walkCard(place: String, title: String, line: String, meta: String, colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(place)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.28), in: Capsule())
                        Text(title)
                            .font(.title3.bold())
                            .lineLimit(2)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                }
                .frame(height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(meta)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(10)
            .frame(width: 250, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel("\(title). \(line)")
    }

    private func iconButton(_ symbol: String, label: String, showsDot: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if showsDot {
                        Circle()
                            .fill(Theme.danger)
                            .frame(width: 8, height: 8)
                            .offset(x: -8, y: 10)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(SoftPress())
        .accessibilityLabel(label)
    }
}

private struct SoftPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}

private extension View {
    func rise(shown: Bool, index: Int, reduceMotion: Bool) -> some View {
        opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? nil : .spring(duration: 0.48).delay(Double(index) * 0.06), value: shown)
    }
}
