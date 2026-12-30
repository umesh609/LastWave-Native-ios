import SwiftUI
import UIKit


struct ScreenScaffold<Content: View>: View {
    var title: String? = nil
    var subtitle: String? = nil
    var showsBackdrop: Bool = false
    @ViewBuilder var content: () -> Content

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.lastWaveRootTopInset) private var rootTopInset
    @State private var localTopInset: CGFloat = 0

    var body: some View {
        let metrics = layout.metrics
        let compensatingTop = max(0, rootTopInset - localTopInset)
        let topBg = theme.isPureBlack
            ? Color.black
            : (theme.mode == .light ? Color(hex: 0xF2F2F7) : Color(hex: 0x0C0C0E))

        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                if title != nil || subtitle != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        if let title {
                            Text(title)
                                .font(.system(.largeTitle, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                        }
                        if let subtitle {
                            Text(subtitle)
                                .font(.system(.subheadline))
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .padding(.top, 6)
                }
                content()
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 14 + compensatingTop)
            .padding(.bottom, bottomClearance + 24)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge(.bottom)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onChange(of: geo.safeAreaInsets.top, initial: true) { _, val in
                        if localTopInset != val { localTopInset = val }
                    }
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                if compensatingTop > 0 {
                    topBg
                        .frame(height: compensatingTop)
                }
                LinearGradient(
                    colors: [topBg, topBg.opacity(0.84), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 14)
            }
            .background(topBg.ignoresSafeArea(edges: .top))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .background {
            if showsBackdrop {
                AppBackdrop()
            }
        }
    }
}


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
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer(minLength: 12)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(theme.accentOnBackground)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .pressScaleFeedback(scale: 0.94)
            }
        }
    }
}


struct SearchInputField: View {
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
                .foregroundStyle(isFocused ? theme.accentOnSurface : theme.secondaryText)
            TextField(placeholder, text: $text)
                .font(.system(.body))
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
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Clear text")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .cardSurface(cornerRadius: 22, tint: theme.accent, intensity: 0.6, elevation: 0.5)
    }
}

struct InputField: View {
    let title: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var keyboard: UIKeyboardType = .default
    @Binding var text: String

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.system(.subheadline))
            .foregroundStyle(theme.primaryText)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 0.7)
            )
        }
    }
}

struct TextEditorField: View {
    let title: String
    @Binding var text: String
    var minHeight: CGFloat = 96

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            TextEditor(text: $text)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .scrollContentBackground(.hidden)
                .frame(minHeight: minHeight)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.hairline, lineWidth: 0.7)
                )
        }
    }
}


struct ChoiceChip: View {
    let title: String
    var systemImage: String? = nil
    var isSelected: Bool = false
    var tint: Color? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeTint = tint ?? theme.accent
        let label = HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
            }
            Text(title)
                .font(.system(.caption, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? activeTint.contrastingForeground : theme.primaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            if isSelected {
                Capsule(style: .continuous)
                    .fill(activeTint)
            } else {
                Capsule(style: .continuous)
                    .fill(theme.subtleFill)
                    .overlay(Capsule(style: .continuous).strokeBorder(theme.hairlineBorder, lineWidth: 0.5))
            }
        }
        .frame(minHeight: 40)
        .contentShape(Capsule(style: .continuous))
        .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isSelected)

        if let action {
            Button(action: action) { label }
                .pressScaleFeedback(scale: 0.95)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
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
        let rawColor = tint ?? theme.accent
        let readableColor = rawColor.contrastRatio(against: theme.surface) >= 3.2 ? rawColor : theme.accentOnSurface
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(readableColor)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(rawColor.opacity(theme.isDark ? 0.18 : 0.14)))
        .overlay(Capsule(style: .continuous).strokeBorder(readableColor.opacity(0.34), lineWidth: 0.6))
    }
}


struct EmptyStateCard: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(theme.secondaryText.opacity(0.85))
                .padding(.bottom, 2)
            Text(title)
                .font(.system(.headline, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.system(.subheadline))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 300)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.accentOnSurface)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule(style: .continuous).fill(theme.subtleFill))
                    .padding(.top, 6)
                    .pressScaleFeedback(scale: 0.96)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
    }
}

struct ErrorBanner: View {
    let message: String
    var title: String? = nil
    var systemImage: String = "exclamationmark.circle"
    var retryTitle: String? = nil
    var onRetry: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                }
                Text(message)
                    .font(.system(.footnote))
                    .foregroundStyle(title == nil ? theme.primaryText : theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if let retryTitle, let onRetry {
                Button(retryTitle, action: onRetry)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule(style: .continuous).fill(theme.subtleFill))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .pressScaleFeedback(scale: 0.94)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                )
        )
    }
}

struct LoadingShimmerCard: View {
    var height: CGFloat = 150
    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(theme.surfaceElevated)
            .frame(height: height)
            .overlay {
                if !reduceMotion {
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
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}


struct ToastOverlay: View {
    let message: String
    var systemImage: String = "checkmark.circle.fill"
    var onTap: () -> Void = {}

    @Environment(ThemeController.self) private var theme

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                Text(message)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.surfaceElevated)
                    .overlay(Capsule(style: .continuous).strokeBorder(theme.hairlineBorder, lineWidth: 0.5))
                    .shadow(color: .black.opacity(theme.isDark ? 0.32 : 0.10), radius: 10, x: 0, y: 4)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss notification: \(message)")
    }
}


struct ToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var tint: Color? = nil
    @Binding var isOn: Bool

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let rawTint = tint ?? theme.accent
        let iconFg = rawTint.contrastRatio(against: theme.surface) >= 3.2 ? rawTint : theme.accentOnSurface
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(iconFg)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(rawTint.opacity(0.16)))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption))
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


struct SheetHeader: View {
    let title: String
    var subtitle: String? = nil
    var onDismiss: () -> Void

    @Environment(ThemeController.self) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 40))
            .accessibilityLabel("Close")
        }
    }
}
