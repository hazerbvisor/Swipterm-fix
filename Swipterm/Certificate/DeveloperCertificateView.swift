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
        @State private var isPresentingPassword = false
        @State private var isConfirmingDelete = false
        @State private var pendingFile = Data()
        @State private var pendingSelection: Result<Data, any Error>?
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
                    Section("Actions") {
                        Button("Import from File") {
                            pendingFile = Data()
                            pendingSelection = nil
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
                .sheet(isPresented: $isPresentingFileImporter, onDismiss: finishFileSelection) {
                    CertificateDocumentPicker { selection in
                        pendingSelection = selection
                        isPresentingFileImporter = false
                    }
                }
                .sheet(isPresented: $isPresentingMacImporter) {
                    MacCertificateImportView()
                }
                .valueAlert(String(localized: "Password"), isPresented: $isPresentingPassword) { password in
                    defer { pendingFile = Data() }
                    store.importCertificate(pendingFile, password: password)
                }
                .alert($alert)
            }
        }

        private func finishFileSelection() {
            guard let selection = pendingSelection else { return }
            pendingSelection = nil
            switch selection {
            case let .success(data):
                pendingFile = data
                isPresentingPassword = true
            case let .failure(error):
                store.importFailure = error.localizedDescription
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
