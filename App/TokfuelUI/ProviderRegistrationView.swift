import SwiftUI
import TokfuelCore

public struct ProviderRegistrationView: View {
    private let detected: Set<UsageProvider>
    private let onRegister: (Set<UsageProvider>) -> Void
    @State private var selection: Set<UsageProvider>

    public init(detected: Set<UsageProvider>, suggested: Set<UsageProvider>,
                onRegister: @escaping (Set<UsageProvider>) -> Void) {
        self.detected = detected
        self.onRegister = onRegister
        _selection = State(initialValue: suggested)
    }

    /// 見つかったものを先に出す。探さなくても、たいていは上から見て「登録」を押すだけで済む。
    private var providers: [UsageProvider] {
        UsageProvider.allCases.filter(detected.contains)
            + UsageProvider.allCases.filter { !detected.contains($0) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("使用量を見るプロバイダを登録")
                    .font(.system(size: 20, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Tokfuel は選んだものだけを読みます。あとから設定で変えられます。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(providers) { provider in
                    if provider != providers.first { Divider().padding(.leading, 32) }
                    row(provider)
                }
            }
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
            HStack {
                Spacer()
                Button("登録") { onRegister(selection) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection.isEmpty)
            }
        }
        .frame(width: 400)
    }

    private func row(_ provider: UsageProvider) -> some View {
        Toggle(isOn: Binding(
            get: { selection.contains(provider) },
            set: { if $0 { selection.insert(provider) } else { selection.remove(provider) } })) {
            HStack(spacing: 12) {
                ProviderDot(provider: provider)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName)
                        .font(.system(size: 13, weight: .medium))
                    Text(detected.contains(provider)
                         ? provider.readsDescription : "この Mac には見つかりません")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
