import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Deliberately contains no cloud service, generation or hardware dependency.
/// The shared Device screen receives only a presentation callback; this view is
/// compiled into the Internal target, never into the consumer binary.
@MainActor
struct InternalMaterialImportView: View {
    @Bindable var model: DiaryOneAppModel
    var blocksLibraryChanges: Bool
    var isChinese: Bool = true

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var showingFiles = false
    @State private var importTask: Task<Void, Never>?
    @State private var feedback: String?
    @State private var metadataSummary: String?
    @State private var pickerError: String?

    private var isBusy: Bool { model.isImporting || importTask != nil }
    private var selectionDisabled: Bool { isBusy || model.isProcessing || blocksLibraryChanges }
    private func text(_ chinese: String, _ english: String) -> String { isChinese ? chinese : english }

    var body: some View {
        let photosLabel = text("从相册选择", "Choose from Photos")
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $selectedPhotos,
                                 maxSelectionCount: PhotoLibraryImportService.maximumItemCount,
                                 matching: .any(of: [.images, .videos]),
                                 preferredItemEncoding: .current,
                                 photoLibrary: .shared()) {
                        Label(photosLabel, systemImage: "photo.on.rectangle")
                    }
                    .disabled(selectionDisabled)
                    .accessibilityIdentifier("internal.import.photos")

                    Button { showingFiles = true } label: {
                        Label(text("从文件选择", "Choose from Files"), systemImage: "folder")
                    }
                    .disabled(selectionDisabled)
                    .accessibilityIdentifier("internal.import.files")
                } footer: {
                    Text(text("仅导入你主动选择的照片和视频，保存到本机。不会自动生成记忆或上传；外部原文件不会改变。每次最多 150 项。",
                              "Only the photos and videos you choose are copied to this iPhone. Import does not generate memories or upload anything. External originals remain unchanged. Up to 150 items per selection."))
                }

                if blocksLibraryChanges || model.isProcessing {
                    Section {
                        Label(text("当前任务结束后可继续导入", "Import will be available when the current task finishes"),
                              systemImage: "clock")
                            .foregroundStyle(Color.d1TextSecondary)
                    }
                }

                if let progress = model.importProgress {
                    Section {
                        ProgressView(value: progress.fraction) {
                            Text(text("正在导入素材", "Importing media"))
                        } currentValueLabel: {
                            Text("\(progress.completed) / \(progress.total)")
                        }
                        Button(text("取消导入", "Cancel import"), role: .cancel) { importTask?.cancel() }
                            .accessibilityIdentifier("internal.import.cancel")
                    } footer: {
                        Text(text("取消或失败时不会保存本次选择的部分素材。", "A cancelled or failed selection does not leave a partial import."))
                    }
                }

                if !FrontendReviewBuild.allowsInternalCloudTools, !isBusy, let status = LifeImportStatus.resolve(
                    progress: nil, outcome: model.lastImportOutcome,
                    storedItemCount: model.rawAssets.count
                ) {
                    Section {
                        LifeImportStatusBanner(status: status, onOpenDetails: nil)
                            .listRowInsets(EdgeInsets())
                    }
                }

                if let feedback {
                    Section {
                        Text(feedback)
                            .font(.d1Caption)
                            .accessibilityIdentifier("internal.import.receipt")
                        if let metadataSummary {
                            Text(metadataSummary)
                                .font(.d1Caption)
                                .foregroundStyle(Color.d1TextSecondary)
                                .accessibilityIdentifier("internal.import.metadata")
                        }
                    }
                }

                Section {
                    LabeledContent(text("本机测试素材", "Local test media"), value: "\(model.rawAssets.count)")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                    Text(text("文件来源保留为本地测试素材，不会伪装成设备拍摄。云端接入需另行确认。",
                              "Files remain identified as local test imports, never device captures. Cloud integration requires separate acceptance."))
                    Text(text("保留所选素材中可读取的拍摄时间和地点；缺失信息不会用导入时间或当前位置补齐。后端和算法尚未接入。",
                              "Available capture time and location are retained. Missing metadata is not replaced with import time or your current location. Backend and algorithm services are not connected."))
                    Text(text("导入文件后，请勿安装不支持本地文件来源的旧版本。仅保存导入前的索引记录，不会额外复制整套素材备份。",
                              "After importing files, do not install an older build that lacks Files-source support. A pre-import index receipt is saved, not an extra full-media backup."))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .d1ScreenBackground()
            .navigationTitle(text("导入素材（测试）", "Import media (test)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(text("关闭", "Close"))
                        .disabled(isBusy)
                }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { result in
            guard !selectionDisabled else { return }
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                beginImport { await model.importFiles(urls) }
            case .failure(let error):
                let nsError = error as NSError
                if nsError.domain != NSCocoaErrorDomain || nsError.code != NSUserCancelledError {
                    pickerError = text("无法打开所选文件。请确认文件已下载，然后重试。", "The selected files could not be opened. Download them if needed, then try again.")
                }
            }
        }
        .onChange(of: selectedPhotos) { _, items in
            guard !items.isEmpty, !selectionDisabled else { return }
            beginImport {
                await model.importPhotos(items)
                selectedPhotos = []
            }
        }
        .alert(text("导入未完成", "Import did not finish"), isPresented: errorPresented) {
            Button(text("好", "OK")) { pickerError = nil; model.alert = nil }
        } message: {
            Text(pickerError ?? model.alert?.message ?? "")
        }
        .onDisappear { importTask?.cancel() }
        .task { await model.start() }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { pickerError != nil || model.alert != nil }, set: { presented in
            if !presented { pickerError = nil; model.alert = nil }
        })
    }

    private func beginImport(_ operation: @escaping @MainActor () async -> Void) {
        guard !selectionDisabled else { return }
        feedback = nil
        metadataSummary = nil
        model.dismissNotice()
        importTask = Task { @MainActor in
            await operation()
            switch model.lastImportOutcome {
            case .imported(let receipt):
                feedback = text("已导入 \(receipt.importedAssets.count) 项素材到本机，跳过 \(receipt.duplicateCount) 项重复文件。没有上传。",
                                "Imported \(receipt.importedAssets.count) items locally; skipped \(receipt.duplicateCount) duplicates. Nothing was uploaded.")
                if !receipt.importedAssets.isEmpty {
                    let previews = receipt.importedAssets.map(ImportMetadataPreview.init(asset:))
                    let timed = previews.filter(\.hasCapturedTime).count
                    let located = previews.filter(\.hasLocation).count
                    metadataSummary = text("本次新增素材：\(timed) 项有拍摄时间，\(located) 项有地理信息。无时区的时间会保留原始值，等待接口对接，不推断绝对时间。",
                                           "New items: \(timed) have capture times; \(located) have locations. Unzoned times retain their original values for integration without an assumed absolute time.")
                }
            case .cancelled:
                feedback = text("导入已取消，未保存部分素材。", "Import cancelled. No partial selection was saved.")
            case .failed, nil:
                break
            }
            importTask = nil
        }
    }
}
