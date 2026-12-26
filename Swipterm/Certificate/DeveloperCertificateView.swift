#if DEBUG || SIDELOAD
    import Perception
    import SwiftUI
    import UniformTypeIdentifiers
    import UIKit

    struct DeveloperCertificateRow: View {
        @Environment(DeveloperCertificateStore.self) private var store

        var body: some View {
            WithPerceptionTracking {
                NavigationLink {
                    DeveloperCertificateView()
                } label: {
                    LabeledContentCompat("Developer Certificate") {
                        Text(statusText)
                    }
                }
            }
        }

        private var statusText: LocalizedStringKey {
            switch store.status {
            case .notConfigured: "Not Configured (certificate)"
            case .valid: "Configured (certificate)"
            case .expired: "Expired"
            case .teamMismatch: "Team Mismatch"
            }
        }
    }

    struct DeveloperCertificateView: View {
        @Environment(DeveloperCertificateStore.self) private var store

        @State private var isPresentingFileImporter = false
        @State private var isPresentingMacImporter = false
        @State private var isConfirmingDelete = false
        @State private var pendingFile: Data?
        @State private var certificatePassword = ""
        @State private var fileImportError: String?
        @State private var fileImportMessage: String?
        @State private var receivedPickerResult = false
        @State private var alert: AlertState?

        var body: some View {
            WithPerceptionTracking {
                Form {
                    if let certificate = store.certificate {
                        Section {
                            LabeledContentCompat("Name", value: certificate.name)
                            LabeledContentCompat("Team ID", value: certificate.teamIdentifier)
                            LabeledContentCompat("Expiration Date") {
                                Text(certificate.expirationDate, format: .dateTime.year().month().day())
                            }
                        }
                    }
                    if pendingFile != nil {
                        Section("Finish Certificate Import") {
                            Text("Certificate selected. Enter its password, then tap Import Certificate.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            SecureField("Password (if required)", text: $certificatePassword)
                                .textContentType(.password)
                                .submitLabel(.done)
                                .onSubmit(importSelectedCertificate)
                            Button("Import Certificate", action: importSelectedCertificate)
                            Button("Cancel", role: .cancel) {
                                clearFileSelection()
                            }
                        }
                    }
                    if let fileImportError {
                        Section {
                            Text(fileImportError)
                                .foregroundStyle(.red)
                        }
                    } else if let fileImportMessage {
                        Section {
                            Text(fileImportMessage)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("Actions") {
                        Button("Import from File") {
                            clearFileSelection()
                            receivedPickerResult = false
                            isPresentingFileImporter = true
                        }
                        Button("Import from Mac") {
                            isPresentingMacImporter = true
                        }
                        if store.canImportFromSideStore {
                            Button("Import from SideStore") {
                                store.importFromSideStore()
                            }
                        }
                        if store.certificate != nil {
                            Button("Delete", role: .destructive) {
                                isConfirmingDelete = true
                            }
                            .confirmationDialog("Delete Developer Certificate?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    do {
                                        try store.delete()
                                    } catch {
                                        alert = AlertState(
                                            String(localized: "Couldn’t Delete Developer Certificate"),
                                            errorMessage: error.localizedDescription
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Developer Certificate")
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $isPresentingFileImporter, onDismiss: {
                    if !receivedPickerResult {
                        fileImportMessage = String(localized: "No certificate was received. Choose the file again.")
                    }
                }) {
                    CertificateDocumentPicker { selection in
                        // Store the outcome immediately; do not depend on modal dismissal ordering.
                        handleFileSelection(selection)
                        isPresentingFileImporter = false
                    }
                }
                .sheet(isPresented: $isPresentingMacImporter) {
                    MacCertificateImportView()
                }
                .alert($alert)
            }
        }

        private func clearFileSelection() {
            pendingFile = nil
            certificatePassword = ""
            fileImportError = nil
            fileImportMessage = nil
        }

        private func handleFileSelection(_ selection: Result<Data, any Error>?) {
            receivedPickerResult = true
            clearFileSelection()
            guard let selection else {
                fileImportMessage = String(localized: "No certificate selected.")
                return
            }
            switch selection {
            case let .success(data):
                pendingFile = data
            case let .failure(error):
                fileImportError = error.localizedDescription
            }
        }

        private func importSelectedCertificate() {
            guard let pendingFile else { return }
            defer { certificatePassword = "" }
            do {
                // Same validation and persistence used by importCertificate.
                try store.saveImportedCertificate(pendingFile, password: certificatePassword)
                clearFileSelection()
                fileImportMessage = String(localized: "Certificate imported.")
            } catch {
                // Keep the selection so the user can correct a mistyped password.
                fileImportError = error.localizedDescription
            }
        }
    }

    // Use an import (copy) operation rather than opening a credential in place.
    // SwiftUI owns the presentation; UIKit reports selection and cancellation.
    private struct CertificateDocumentPicker: UIViewControllerRepresentable {
        let onResult: (Result<Data, any Error>?) -> Void

        func makeCoordinator() -> Coordinator {
            Coordinator(onResult: onResult)
        }

        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pkcs12], asCopy: true)
            picker.allowsMultipleSelection = false
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {
            context.coordinator.onResult = onResult
        }

        @MainActor
        final class Coordinator: NSObject, UIDocumentPickerDelegate {
            var onResult: (Result<Data, any Error>?) -> Void
            private var finished = false

            init(onResult: @escaping (Result<Data, any Error>?) -> Void) {
                self.onResult = onResult
            }

            func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard !finished else { return }
                guard let url = urls.first else {
                    finish(nil)
                    return
                }
                let selection: Result<Data, any Error> = Result {
                    try url.withSecurityScopedAccess {
                        try Data(contentsOf: url)
                    }
                }
                finish(selection)
            }

            func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
                finish(nil)
            }

            private func finish(_ result: Result<Data, any Error>?) {
                guard !finished else { return }
                finished = true
                onResult(result)
            }
        }
    }

    struct CertificateImportFailureModifier: ViewModifier {
        let isEnabled: Bool

        @Environment(DeveloperCertificateStore.self) private var store

        func body(content: Content) -> some View {
            WithPerceptionTracking {
                let alert = isEnabled ? store.importFailure.map {
                    AlertState(String(localized: "Couldn’t Import Developer Certificate"), errorMessage: $0)
                } : nil
                content
                    .alert(Binding<AlertState?> {
                        alert
                    } set: { _ in
                        store.importFailure = nil
                    })
            }
        }
    }
#endif
