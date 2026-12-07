import SwiftUI

/// Plozz's look: a deep blue-black, white primary actions, soft translucent chips, large rounded artwork.
enum Plozz {
    static let background = Color(red: 0.035, green: 0.043, blue: 0.067)
    static let rail = Color(red: 0.055, green: 0.067, blue: 0.098)
    static let tile = Color(red: 0.13, green: 0.15, blue: 0.19)
    static let tileHover = Color(red: 0.19, green: 0.21, blue: 0.26)
    static let accent = Theme.gold // Plozz blue, see Support.swift
    static let margin: CGFloat = 48
    static let cardWidth: CGFloat = 300
    static let corner: CGFloat = 14

    static let backgroundGradient = LinearGradient(
        colors: [Color(red: 0.06, green: 0.075, blue: 0.115), background],
        startPoint: .top, endPoint: .bottom)
}

/// The big white capsule: Play, with how far you are and how long is left (Plozz's hero button).
struct PlozzPlayButton: View {
    let film: Film
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library

    var body: some View {
        let progress = library.progress(film)
        let left = film.seconds.map { max(0, $0 - library.resumeSeconds(film)) }
        Button { app.play(film) } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill").font(.system(size: 17, weight: .bold))
                if let progress {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.black.opacity(0.18))
                        Capsule().fill(.black).frame(width: 64 * progress)
                    }
                    .frame(width: 64, height: 5)
                    if let left { Text(left.runtimeText).font(.system(size: 16, weight: .semibold)) }
                } else {
                    Text("Play").font(.system(size: 16, weight: .semibold))
                    if let total = film.seconds { Text(total.runtimeText).font(.system(size: 14)).foregroundStyle(.black.opacity(0.55)) }
                }
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 26)
            .frame(height: 50)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressFade())
        .accessibilityLabel(progress == nil ? "Play \(film.title)" : "Resume \(film.title)")
    }
}

/// Round translucent icon buttons beside Play.
struct PlozzRoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(PressFade())
        .help(label)
        .accessibilityLabel(label)
    }
}

struct PressFade: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Section title over a rail.
struct RailTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A horizontal rail of cards with Plozz's spacing.
struct Rail<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RailTitle(text: title).padding(.horizontal, Plozz.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 22) { content }
                    .padding(.horizontal, Plozz.margin)
                    .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

extension Film {
    /// "2020 · Animation · Fantasy", as Plozz writes it under a title.
    var plozzMeta: String {
        var parts: [String] = []
        if let label = episodeLabel { parts.append(label) }
        if let year = info?.year { parts.append(String(year)) }
        parts += (info?.genres ?? []).prefix(3)
        if let rating = info?.rating { parts.append(rating) }
        return parts.joined(separator: " · ")
    }
}
