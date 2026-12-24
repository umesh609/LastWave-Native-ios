import SwiftUI
import UIKit

// MARK: - Screen Scaffold

/// Standard scrollable screen with consistent safe-area padding and section rhythm.
struct ScreenScaffold<Content: View>: View {
    var title: String? = nil
    var subtitle: String? = nil
    var showsBackdrop: Bool = false
    @ViewBuilder var content: () -> Content

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                if title != nil || subtitle != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        if let title {
                            Text(title)
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                        }
                        if let subtitle {
                            Text(subtitle)
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .padding(.top, 6)
                }
                content()
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, metrics.miniPlayerHeight + 116)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background {
            if showsBackdrop {
                AppBackdrop(accentColors: appModel.artworkMeshColors.isEmpty ? nil : appModel.artworkMeshColors, transitionKey: "screen-\(appModel.selectedTab.rawValue)")
            }
        }
    }
}

// MARK: - Section Header

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer(minLength: 12)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
        }
    }
}

// MARK: - Glass Text Field / Search

struct GlassSearchField: View {
    let placeholder: String
    @Binding var text: String
    var submitLabel: SubmitLabel = .search
    var onSubmit: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFocused ? theme.accent : theme.secondaryText)
            TextField(placeholder, text: $text)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(theme.primaryText)
                .focused($isFocused)
                .submitLabel(submitLabel)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear text")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .liquidGlass(cornerRadius: 22, tint: theme.accent, intensity: 0.6, elevation: 0.5)
    }
}

struct GlassInputField: View {
    let title: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var keyboard: UIKeyboardType = .default
    @Binding var text: String

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(theme.primaryText)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.mode == .light ? Color.white.opacity(0.55) : Color.white.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 0.7)
            )
        }
    }
}

struct GlassTextEditor: View {
    let title: String
    @Binding var text: String
    var minHeight: CGFloat = 96

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            TextEditor(text: $text)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .scrollContentBackground(.hidden)
                .frame(minHeight: minHeight)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.mode == .light ? Color.white.opacity(0.55) : Color.black.opacity(0.28))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.hairline, lineWidth: 0.7)
                )
        }
    }
}

// MARK: - Chips & Badges

struct GlassChip: View {
    let title: String
    var systemImage: String? = nil
    var isSelected: Bool = false
    var tint: Color? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let label = HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
            }
            Text(title)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? Color.white : theme.primaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            if isSelected {
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [tint ?? theme.accent, (tint ?? theme.accentSecondary).opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                Capsule(style: .continuous)
                    .fill(theme.mode == .light ? Color.white.opacity(0.5) : Color.white.opacity(0.08))
                    .overlay(Capsule(style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.7))
            }
        }

        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }
}

struct StatusBadge: View {
    let text: String
    var symbol: String = "checkmark.seal.fill"
    var tint: Color? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let color = tint ?? theme.accent
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(color.opacity(0.16)))
        .overlay(Capsule(style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 0.6))
    }
}

// MARK: - Empty / Error / Loading States

struct EmptyStateCard: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [theme.accent.opacity(0.35), theme.accentSecondary.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(title)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(GlassCapsuleButtonStyle(prominent: true))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .liquidGlass(cornerRadius: 28)
    }
}

struct ErrorBanner: View {
    let message: String
    var retryTitle: String? = nil
    var onRetry: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let retryTitle, let onRetry {
                    Button(retryTitle, action: onRetry)
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.orange.opacity(0.3), lineWidth: 0.8))
        )
    }
}

struct LoadingShimmerCard: View {
    var height: CGFloat = 150
    @Environment(ThemeController.self) private var theme
    @State private var phase: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(theme.mode == .light ? Color.white.opacity(0.45) : Color.white.opacity(0.06))
            .frame(height: height)
            .overlay {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.22), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.55)
                    .offset(x: phase * proxy.size.width * 1.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .onAppear {
                withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

// MARK: - Toast

struct ToastOverlay: View {
    let message: String
    var onTap: () -> Void = {}

    @Environment(ThemeController.self) private var theme

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(theme.accent)
                Text(message)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .liquidGlass(cornerRadius: 22, tint: theme.accent, intensity: 0.8, elevation: 1.2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss notification: \(message)")
    }
}

// MARK: - Toggle Row

struct GlassToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var tint: Color? = nil
    @Binding var isOn: Bool

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint ?? theme.accent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill((tint ?? theme.accent).opacity(0.16)))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(tint ?? theme.accent)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sheet Chrome

struct SheetGlassHeader: View {
    let title: String
    var subtitle: String? = nil
    var onDismiss: () -> Void

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
            }
            .buttonStyle(GlassIconButtonStyle(size: 36))
            .accessibilityLabel("Close")
        }
    }
}
