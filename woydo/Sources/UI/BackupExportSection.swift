import SwiftUI
import UniformTypeIdentifiers

/// Exports the router's sysupgrade configuration archive through the system file exporter.
struct BackupExportSection: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"

    @State private var isConfirming = false
    @State private var isConfirmingUnencryptedHTTP = false
    @State private var isExporting = false
    @State private var showsFileExporter = false
    @State private var document = BackupDocument(data: Data())
    @State private var failure: AppModel.Failure?

    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "archivebox")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.primary)
                Text(L10n.string("settings.backup", locale: locale))
                    .font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                Spacer(minLength: 4)
                Text(".tar.gz")
                    .font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
            }
            if model.options.demo {
                Text(L10n.string("backup.demo_unavailable", locale: locale))
                    .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
            } else {
                Button {
                    isConfirming = true
                } label: {
                    HStack(spacing: 8) {
                        if isExporting { ProgressView().tint(Theme.onPrimary) }
                        else { Image(systemName: "arrow.down.to.line") }
                        Text(L10n.string(isExporting ? "backup.preparing" : "backup.export", locale: locale))
                    }
                    .font(Typo.labelLg)
                    .foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
            }
        }
        .stitchCard()
        .confirmationDialog(L10n.string("backup.confirm.title", locale: locale), isPresented: $isConfirming, titleVisibility: .visible) {
            Button(L10n.string("backup.confirm.action", locale: locale)) {
                if model.https {
                    Task { await createBackup() }
                } else {
                    isConfirmingUnencryptedHTTP = true
                }
            }
            Button(L10n.string("client.rename.cancel", locale: locale), role: .cancel) {}
                .accessibilityLabel(Text(L10n.string("client.rename.cancel", locale: locale)))
                .accessibilityIdentifier("backup.confirm.cancel")
        } message: {
            Text(L10n.string("backup.confirm.message", locale: locale))
        }
        .alert(L10n.string("backup.http.title", locale: locale), isPresented: $isConfirmingUnencryptedHTTP) {
            Button(L10n.string("backup.http.action", locale: locale), role: .destructive) {
                Task { await createBackup() }
            }
            Button(L10n.string("client.rename.cancel", locale: locale), role: .cancel) {}
        } message: {
            Text(L10n.string("backup.http.message", locale: locale))
        }
        .fileExporter(
            isPresented: $showsFileExporter,
            document: document,
            contentType: .gzip,
            defaultFilename: "woydo-config-backup.tar.gz"
        ) { result in
            document = BackupDocument(data: Data())
            if case .failure(let error) = result, !ErrorDiagnostic.isCancellation(error) {
                failure = AppModel.Failure(.backupFile, key: "backup.export.failed", raw: ErrorDiagnostic.detail(error))
            }
        }
        .alert(L10n.string("backup.error.title", locale: locale), isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            Button(L10n.string("common.ok", locale: locale), role: .cancel) { failure = nil }
        } message: {
            Text(failure?.details ?? "")
        }
    }

    @MainActor
    private func createBackup() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            let data = try await model.createBackup()
            document = BackupDocument(data: data)
            showsFileExporter = true
        } catch BackupExportError.tooLarge {
            failure = AppModel.Failure(.backupTooLarge, key: "backup.error.too_large", raw: "Router plugin: too_large")
        } catch {
            failure = AppModel.Failure(error, fallback: "backup.error.failed")
        }
    }
}

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.gzip] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
