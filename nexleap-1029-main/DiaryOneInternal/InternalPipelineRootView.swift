import PhotosUI
import SwiftUI

@MainActor
struct InternalPipelineRootView: View {
    @Bindable var model: DiaryOneAppModel
    @Bindable var cloudJobs: InternalCloudJobController

    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var deletionCandidate: LocalDay?

    var body: some View {
        NavigationStack {
            List {
                internalOnlySection
                importSection
                pipelineSection
                daysSection
            }
            .navigationTitle("Diary One Internal")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await model.reload()
            }
        }
        .task {
            await model.start()
            await cloudJobs.start()
        }
        .onChange(of: selectedItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                await model.importPhotos(newItems)
                selectedItems.removeAll()
            }
        }
        .alert(item: $model.alert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: deletionPresentation,
            titleVisibility: .visible
        ) {
            if let day = deletionCandidate {
                Button("Delete Test Day", role: .destructive) {
                    deletionCandidate = nil
                    Task { await model.deleteDay(day) }
                }
            }
            Button("Cancel", role: .cancel) {
                deletionCandidate = nil
            }
        } message: {
            Text("This removes the imported test media, prepared evidence bundles, processing traces, and generated results stored by Diary One Internal for this day.")
        }
        .confirmationDialog(
            "Upload this imported day?",
            isPresented: uploadConfirmationPresentation,
            titleVisibility: .visible
        ) {
            Button(cloudJobs.confirmationButtonTitle) {
                cloudJobs.confirmUpload()
            }
            Button("Cancel", role: .cancel) {
                cloudJobs.cancelPreparedUpload()
            }
        } message: {
            Text(cloudJobs.confirmationMessage)
        }
        .safeAreaInset(edge: .bottom) {
            if let notice = model.notice {
                NoticeBar(message: notice) {
                    model.dismissNotice()
                }
            }
        }
    }

    private var internalOnlySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Internal research tool", systemImage: "wrench.and.screwdriver.fill")
                    .font(.headline)
                Text("Not consumer UI")
                    .font(.subheadline.weight(.semibold))
                Text("Use this target to exercise the photo-library source and the shared phone/cloud pipeline while hardware capture is unavailable.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.orange.opacity(0.14))
    }

    private var importSection: some View {
        Section("Research Source") {
            PhotosPicker(
                selection: $selectedItems,
                maxSelectionCount: PhotoLibraryImportService.maximumItemCount,
                matching: .any(of: [.images, .videos]),
                preferredItemEncoding: .current,
                photoLibrary: .shared()
            ) {
                Label("Import Photos & Videos", systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.isImporting || model.isProcessing || cloudJobs.blocksLibraryChanges)

            if let progress = model.importProgress {
                ProgressView(value: progress.fraction) {
                    Text(progress.phase)
                } currentValueLabel: {
                    Text("\(progress.completed) / \(progress.total)")
                }
            }

            LabeledContent("Source identity", value: RawAssetSource.photoLibraryTest.rawValue)
            Text("The importer commits each selection atomically, keeps capture-time lineage, and skips exact byte duplicates.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var pipelineSection: some View {
        Section("Pipeline") {
            Picker("Mode", selection: $model.pipelineMode) {
                ForEach(MemoryPipelineMode.allCases) { mode in
                    Text(mode.shortLabel).tag(mode)
                }
            }
            .disabled(model.isProcessing || cloudJobs.blocksLibraryChanges)

            Text(model.pipelineMode.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if model.pipelineMode == .localInteractionPreview {
                Label("Interaction and persistence only — algorithm quality is not evaluated.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } else {
                Label("INTERNAL CLOUD JOB · NOT PRODUCTION · S13 NOT EXECUTED", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)

                TextField("https://staging.example.com", text: $cloudJobs.endpointText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .disabled(cloudJobs.isConnectionBusy)

                SecureField(
                    cloudJobs.hasSavedProfile ? "Bearer token (leave blank to keep saved value)" : "Bearer token",
                    text: $cloudJobs.bearerTokenDraft
                )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(cloudJobs.isConnectionBusy)

                TextField("Leaf certificate SHA-256", text: $cloudJobs.certificatePinText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    .autocorrectionDisabled()
                    .font(.caption.monospaced())
                    .disabled(cloudJobs.isConnectionBusy)

                Button {
                    Task { await cloudJobs.saveProfile() }
                } label: {
                    if cloudJobs.isSavingProfile {
                        HStack {
                            ProgressView()
                            Text("Saving on this iPhone…")
                        }
                    } else {
                        Label("Save Secure Connection", systemImage: "key.fill")
                    }
                }
                .disabled(cloudJobs.isConnectionBusy)

                Button {
                    Task { await cloudJobs.checkService() }
                } label: {
                    if cloudJobs.isCheckingService {
                        HStack {
                            ProgressView()
                            Text("Checking secure service…")
                        }
                    } else {
                        Label("Check Service — No Media", systemImage: "network")
                    }
                }
                .disabled(!cloudJobs.hasSavedProfile || cloudJobs.isConnectionBusy)

                Button {
                    Task {
                        await cloudJobs.resumeOutstandingJobs()
                        await model.reload()
                    }
                } label: {
                    Label("Resume Saved Job", systemImage: "arrow.clockwise.circle")
                }
                .disabled(!cloudJobs.hasSavedProfile || cloudJobs.isConnectionBusy)

                Label(
                    cloudJobs.statusMessage,
                    systemImage: cloudJobs.statusIsError ? "exclamationmark.circle.fill" : "checkmark.circle"
                )
                .font(.footnote)
                .foregroundStyle(cloudJobs.statusIsError ? .red : .secondary)

                Text("Endpoint, token, and certificate pin are kept together in this device’s Keychain. Preparing evidence is local; every upload still requires the day-specific confirmation below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var daysSection: some View {
        Section("Imported Days") {
            if model.isLoading {
                HStack {
                    Spacer()
                    ProgressView("Opening internal archive…")
                    Spacer()
                }
            } else if model.daySummaries.isEmpty {
                ContentUnavailableView(
                    "No Test Media",
                    systemImage: "photo.badge.plus",
                    description: Text("Import a representative day from Photos to begin the shared pipeline.")
                )
            } else {
                ForEach(model.daySummaries) { summary in
                    InternalDayRow(
                        summary: summary,
                        latestRun: model.latestRun(for: summary.day),
                        latestResult: model.latestResult(for: summary.day),
                        isImporting: model.isImporting,
                        activeProcessingDay: model.activeProcessingDay ?? cloudJobs.processingDay,
                        evidenceProgress: model.activeProcessingDay == summary.day ? model.evidenceProgress : nil,
                        generate: {
                            if model.pipelineMode == .localInteractionPreview {
                                Task { await model.generateMemory(for: summary.day) }
                            } else {
                                Task { await cloudJobs.prepareUpload(for: summary.day) }
                            }
                        },
                        delete: {
                            deletionCandidate = summary.day
                        }
                    )
                }
            }
        }
    }

    private var deletionTitle: String {
        guard let deletionCandidate else { return "Delete test day?" }
        return "Delete \(deletionCandidate.rawValue)?"
    }

    private var deletionPresentation: Binding<Bool> {
        Binding(
            get: { deletionCandidate != nil },
            set: { isPresented in
                if !isPresented { deletionCandidate = nil }
            }
        )
    }

    private var uploadConfirmationPresentation: Binding<Bool> {
        Binding(
            get: { cloudJobs.isUploadConfirmationPresented },
            set: { isPresented in
                cloudJobs.isUploadConfirmationPresented = isPresented
                if !isPresented { cloudJobs.uploadConfirmationDismissed() }
            }
        )
    }
}

@MainActor
private struct InternalDayRow: View {
    let summary: DayAssetSummary
    let latestRun: DiaryPipelineRun?
    let latestResult: DiaryDayResult?
    let isImporting: Bool
    let activeProcessingDay: LocalDay?
    let evidenceProgress: EvidenceBuildProgress?
    let generate: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.day.rawValue)
                    .font(.headline.monospacedDigit())
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                Label("\(summary.photoCount)", systemImage: "photo")
                Label("\(summary.videoCount)", systemImage: "video")
                Label("\(summary.assets.count) total", systemImage: "square.stack.3d.up")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if activeProcessingDay == summary.day {
                if let evidenceProgress {
                    ProgressView(value: evidenceProgress.fraction) {
                        Text(evidenceProgress.phase)
                    } currentValueLabel: {
                        Text("\(evidenceProgress.completedAssets) / \(evidenceProgress.totalAssets)")
                    }
                } else {
                    ProgressView("Running shared pipeline…")
                }
            } else if let latestRun {
                LabeledContent("Latest run", value: latestRun.phase.displayName)
                    .font(.subheadline)
                if let error = latestRun.errorMessage, !error.isEmpty {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            HStack {
                Button(action: generate) {
                    Label(
                        latestResult == nil ? "Generate Memory" : "Run Again",
                        systemImage: "play.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImporting || activeProcessingDay != nil)

                Button(role: .destructive, action: delete) {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(isImporting || activeProcessingDay != nil)
            }

            if let latestResult {
                NavigationLink {
                    InternalDayResultView(result: latestResult)
                } label: {
                    Label("Inspect Latest Result", systemImage: "doc.text.magnifyingglass")
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct NoticeBar: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle.fill")
            Text(message)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", action: dismiss)
                .font(.footnote.weight(.semibold))
        }
        .padding(12)
        .background(.regularMaterial)
        .accessibilityElement(children: .combine)
    }
}

private extension DayProcessingPhase {
    var displayName: String {
        rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }
}
