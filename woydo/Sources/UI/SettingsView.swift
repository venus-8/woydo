import SwiftUI
import UIKit

/// Application settings. The parent should present this view from the settings destination.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    @State private var versionCopied = false
    @State private var addressCopied = false
    @State private var editingRouterName = false
    @State private var routerNameDraft = ""

    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }
    private var routerNameKey: String {
        let host = (try? AddressNormalizer.normalize(model.address, https: model.https).hostPort) ?? model.address
        return "router.displayName.\(host)"
    }
    private var routerDisplayName: String { UserDefaults.standard.string(forKey: routerNameKey) ?? "" }
    private var versionLine: String { AppVersion.displayString }
    private var languageCode: String { language.uppercased() }
    private var languageFlag: String {
        switch language {
        case "en": "🇬🇧"
        case "es": "🇪🇸"
        default: "🇷🇺"
        }
    }

    private func languageOption(_ key: LocalizedStringKey, selected: Bool) -> some View {
        HStack {
            Text(key)
            if selected { Image(systemName: "checkmark") }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(title: L10n.string("settings.title", locale: locale))
                connectionCard
                languageCard
                BackupExportSection()

                Button { model.logOut() } label: {
                    Label(routerNameText("Выйти из роутера", "Log out of router", "Cerrar sesión del router"), systemImage: "rectangle.portrait.and.arrow.right")
                        .font(Typo.labelLg)
                        .foregroundStyle(Theme.error)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.errorContainer, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radiusButton).strokeBorder(Theme.outline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    UIPasteboard.general.string = versionLine
                    versionCopied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.5))
                        versionCopied = false
                    }
                } label: {
                    Text(versionCopied ? L10n.string("settings.version.copied", locale: locale) : versionLine)
                        .font(Typo.monoSm)
                        .foregroundStyle(Theme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("settings.version.accessibility"))
                .padding(.top, 12)
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .screenBackground()
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(Theme.success)
                    .frame(width: 40, height: 40)
                    .background(Theme.secondaryContainer, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                VStack(alignment: .leading, spacing: 2) {
                    Text(routerDisplayName.isEmpty ? (model.overview?.board.hostname ?? model.overview?.board.model ?? "Router") : routerDisplayName)
                        .font(Typo.titleMd).foregroundStyle(Theme.onSurface).lineLimit(1)
                    Button {
                        UIPasteboard.general.string = model.connectedTo.isEmpty ? model.address : model.connectedTo
                        addressCopied = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            addressCopied = false
                        }
                    } label: {
                        Text("\(model.username) · \(model.connectedTo.isEmpty ? model.address : model.connectedTo)")
                            .font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(addressCopied ? Text("router.ip_copied") : Text("router.copy_ip"))
                }
                Spacer(minLength: 4)
                Button {
                    routerNameDraft = routerDisplayName.isEmpty ? (model.overview?.board.hostname ?? model.overview?.board.model ?? "Router") : routerDisplayName
                    editingRouterName = true
                } label: { Image(systemName: "pencil").font(Typo.labelMd) }
                    .buttonStyle(.plain).accessibilityLabel(routerNameText("Переименовать роутер", "Rename router", "Renombrar router"))
                Text(model.https ? "HTTPS" : "HTTP")
                    .font(Typo.labelSm).foregroundStyle(Theme.onSecondaryContainer)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Theme.secondaryContainer, in: Capsule())
            }
        }
        .stitchCard(padding: 16)
        .alert(routerNameText("Имя роутера", "Router name", "Nombre del router"), isPresented: $editingRouterName) {
            TextField(routerNameText("Имя роутера", "Router name", "Nombre del router"), text: $routerNameDraft)
            Button(routerNameText("Отмена", "Cancel", "Cancelar"), role: .cancel) { }
            Button(routerNameText("Сохранить", "Save", "Guardar")) { UserDefaults.standard.set(routerNameDraft.trimmingCharacters(in: .whitespacesAndNewlines), forKey: routerNameKey) }
        }
    }

    private var languageCard: some View {
        HStack(spacing: 12) {
            Text(routerNameText("Язык приложения", "App language", "Idioma de la aplicación"))
                .font(Typo.titleMd)
                .foregroundStyle(Theme.onSurface)
            Spacer(minLength: 8)
            Menu {
                Button { language = "en" } label: { languageOption("settings.language.en", selected: language == "en") }
                Button { language = "es" } label: { languageOption("settings.language.es", selected: language == "es") }
                Button { language = "ru" } label: { languageOption("settings.language.ru", selected: language == "ru") }
            } label: {
                HStack(spacing: 8) {
                    Text(languageFlag)
                    Text(languageCode).font(Typo.labelMd)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.onSurfaceVariant)
                }
                .foregroundStyle(Theme.onSurface)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.surfaceLow, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
            }
            .accessibilityLabel(routerNameText("Язык приложения, \(languageCode)", "App language, \(languageCode)", "Idioma de la aplicación, \(languageCode)"))
        }
        .stitchCard(padding: 16)
    }

    private func routerNameText(_ ru: String, _ en: String, _ es: String) -> String {
        switch language { case "en": en; case "es": es; default: ru }
    }
}
