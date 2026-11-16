#if DIARY_ONE_INTERNAL
import Foundation
import Observation
import SwiftUI

enum V4RetryTarget { case queue, job(String), pollJob(String), recap }

@MainActor @Observable final class V4NativeRuntime {
    let identity: NexleapIdentityController
    let client: V4BFFClient
    private let platformSignIn: V4PlatformSignIn
    private let signedOutPreferences: LocalDisplayPreferencesStore
    private(set) var preferences: LocalDisplayPreferencesStore
    private(set) var user: V4NativeUser?
    private(set) var refresh = 0
    var failure: String?
    private var generation = UUID()
    private var generationCredential: V4Credential?
    private var runner: Task<Void, Never>?
    private var runnerRestartRequested = false
    private var setupTask: Task<Void, Never>?
    private var registrationWork: [UUID: Int] = [:]
    private var registrationWaiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]
    private var preparingImport = false
    private var accountDeletionServices: [String: V4AccountDeletionService] = [:]
    private(set) var accountDeletionInProgress = false
    private(set) var accountDeletionBlocked = false
    var importWork: Bool { accountDeletionInProgress || accountDeletionBlocked || preparingImport || (registrationWork[generation] ?? 0) > 0 || (user?.importRegistration.isDraining == true) }
    var canImportMedia: Bool { user != nil && !accountDeletionInProgress && !accountDeletionBlocked }
    private var retryTarget = V4RetryTarget.queue
    private var notifiedFailures = Set<String>()
    private var blockedPollingJobs = Set<String>()
    private var submissionPaused = false

    init() {
        let display = LocalDisplayPreferencesStore.live(storageNamespace: "DiaryOneNativeDisplay")
        signedOutPreferences = display
        preferences = display
        // Public endpoint, never a server API token. Override through build settings.
        let address = Bundle.main.object(forInfoDictionaryKey: "DiaryOneBFFBaseURL") as? String ?? "https://bff.diary.luxe"
        let network = try! V4BFFClient(baseURL: URL(string: address)!, vault: .init(account: "native-production"))
        client = network
        let platform = V4PlatformSignIn()
        platformSignIn = platform
        identity = NexleapIdentityController(gateway: V4IdentityGateway(client: network,
            providerToken: { try await platform.token(for: $0) }, cancelProvider: { platform.cancel() }), defaults: .standard)
    }
    func handleProviderURL(_ url: URL) { _ = platformSignIn.handle(url) }

    func switchAccount() async {
        let previousSetup = setupTask, previousRunner = runner, previousUser = user, previousGeneration = generation
        previousSetup?.cancel(); previousRunner?.cancel()
        generation = UUID(); generationCredential = nil; runner = nil; user = nil; preparingImport = false; failure = nil; refresh += 1
        runnerRestartRequested = false
        accountDeletionInProgress = false; accountDeletionBlocked = false
        preferences = signedOutPreferences
        retryTarget = .queue; notifiedFailures.removeAll(); blockedPollingJobs.removeAll()
        submissionPaused = false
        let operation = generation
        let task = Task { [weak self] in
            await previousSetup?.value
            await previousRunner?.value
            await previousUser?.suspendBackgroundWork()
            guard let self else { return }
            await self.waitForRegistration(previousGeneration)
            guard self.generation == operation, !Task.isCancelled else { return }
            await self.finishSwitchAccount(operation: operation)
        }
        setupTask = task
        await task.value
        if generation == operation { setupTask = nil }
    }
    private func finishSwitchAccount(operation: UUID) async {
        do {
            for scope in try V4AccountDeletionService.recoveryScopes() {
                let service = try deletionService(scope: scope)
                if identity.session?.scopeID == scope { await service.waitUntilIdle() }
                guard generation == operation else { return }
                do {
                    _ = try await service.recoverUnconfirmedDeletion()
                    _ = try await service.recoverConfirmedCleanup()
                }
                catch {
                    guard generation == operation else { return }
                    if identity.session?.scopeID == scope { throw error }
                    failure = "有历史账号的本机清理尚未完成，其记录已保留。当前账号资料未被删除。"
                }
                guard generation == operation else { return }
            }
        } catch { handle(error, operation: operation); return }
        guard let session = identity.session, session.mode == .authenticated,
              UUID(uuidString: session.scopeID) != nil else { return }
        guard let credential = try? client.vault.read(), credential.scope == session.scopeID else {
            identity.cancelAuthentication()
            return
        }
        generationCredential = credential
        let deletion: V4AccountDeletionService
        do {
            deletion = try deletionService(scope: session.scopeID)
            accountDeletionBlocked = try await deletion.blocksLocalWork()
        } catch { handle(error, operation: operation); return }
        guard generation == operation else { return }
        let next = V4NativeUser(scope: session.scopeID, client: client, initialDisplay: signedOutPreferences.snapshot,
            accountDeletionService: deletion)
        user = next
        preferences = next.displayPreferences
        await next.model.start()
        do { try await next.refreshMemory(chinese: preferences.snapshot.language == .simplifiedChinese) }
        catch { handle(error, operation: operation) }
        guard generation == operation, user?.scope == next.scope else { return }
        if accountDeletionBlocked {
            failure = "账号删除尚未取得完整确认，已暂停新的上传和生成。本机资料与恢复记录已保留，不会把登录失效当作删除成功。"
            return
        }
        do { try await drainImportRegistration(next) }
        catch is CancellationError { return }
        catch { handle(error, operation: operation) }
        guard generation == operation, user?.scope == next.scope else { return }
        if let notice = try? next.blockedNotice() { failure = notice; retryTarget = .queue }
        do { try await surfaceRecoverableFailure(next, operation: operation) }
        catch { handle(error, operation: operation) }
        guard generation == operation, self.user === next else { return }
        startRunner(next)
    }
    func imported() async {
        guard let user, case let .imported(receipt) = user.model.lastImportOutcome,
              !receipt.importedAssets.isEmpty else { return }
        // Upload is separately enabled only after the import page accurately
        // describes cloud processing. A local-only notice must never trigger it.
        guard Bundle.main.object(forInfoDictionaryKey: "DiaryOneCloudImportEnabled") as? Bool == true else { return }
        let operation = generation
        do {
            // Persist the receipt signal even while extraction or another
            // registration is busy. Coalesced dates carry their own versions.
            try user.importRegistration.enqueue(receipt.importedAssets)
            try await drainImportRegistration(user)
        } catch is CancellationError { return }
        catch { handle(error, operation: operation) }
    }
    private func drainImportRegistration(_ user: V4NativeUser) async throws {
        guard !accountDeletionInProgress, !accountDeletionBlocked else { throw V4AccountDeletionService.Failure.unconfirmedServerResult }
        guard Bundle.main.object(forInfoDictionaryKey: "DiaryOneCloudImportEnabled") as? Bool == true else { return }
        let operation = generation
        guard self.user === user else { throw CancellationError() }
        registrationWork[operation, default: 0] += 1
        defer {
            let remaining = (registrationWork[operation] ?? 1) - 1
            if remaining == 0 {
                registrationWork.removeValue(forKey: operation)
                let waiters = registrationWaiters.removeValue(forKey: operation) ?? []
                for waiter in waiters { waiter.resume() }
            } else { registrationWork[operation] = remaining }
        }
        let committed = try await user.raw.snapshot()
        guard generation == operation, self.user === user else { throw CancellationError() }
        try V4ImportCommitBridge.recover(rawRoot: user.importCommitRoot, scope: user.scope,
            assets: committed.assets, registration: user.importRegistration)
        guard self.user === user, try user.importRegistration.begin() else { return }
        defer {
            user.importRegistration.finish()
            // Already durable dates can proceed even if registering another
            // date fails. The unresolved marker remains available for Retry.
            if generation == operation, self.user === user, user.hasIntents || user.hasPrepared {
                startRunner(user)
            }
        }
        while let ticket = user.importRegistration.next() {
            try Task.checkCancellation()
            guard generation == operation, self.user === user else { throw CancellationError() }
            let snapshot = try await user.raw.snapshot()
            try Task.checkCancellation()
            guard generation == operation, self.user === user else { throw CancellationError() }
            let assets = snapshot.assets.filter { $0.localDay == ticket.day }
                .sorted { $0.selectionOrder == $1.selectionOrder ? $0.id.uuidString < $1.id.uuidString : $0.selectionOrder < $1.selectionOrder }
            if !assets.isEmpty {
                let registered = try await user.persistRegisteredIntent(assets, revisionID: ticket.version)
                guard generation == operation, self.user === user else { throw CancellationError() }
                if !registered {
                    // More media arrived before this old marker was cleared.
                    // Never change the evidence under an already-bound ID.
                    try user.importRegistration.renew(ticket)
                    continue
                }
            }
            try user.importRegistration.acknowledge(ticket)
            refresh += 1
        }
        guard generation == operation, self.user === user else { throw CancellationError() }
        startRunner(user)
    }
    private func startRunner(_ user: V4NativeUser) {
        guard self.user === user, !accountDeletionInProgress, !accountDeletionBlocked else { return }
        if runner != nil { runnerRestartRequested = true; return }
        runnerRestartRequested = false
        let operation = generation
        runner = Task { [weak self] in
            guard let self else { return }
            var attempts = 0
            defer {
                if self.generation == operation {
                    self.runner = nil
                    let restart = self.runnerRestartRequested
                    self.runnerRestartRequested = false
                    if restart, !Task.isCancelled, self.user === user { self.startRunner(user) }
                }
            }
            while !Task.isCancelled && self.generation == operation {
                var cloudWorkActive = false
                do {
                    let pending = try await user.repository.revisions().filter { ["pending", "processing"].contains($0.status) }
                    cloudWorkActive = pending.contains { !self.blockedPollingJobs.contains($0.jobID) }
                    try await V4JobPollingPass.run(pending, excluding: self.blockedPollingJobs,
                        isCurrent: { self.generation == operation && self.user === user },
                        poll: { saved in
                            let response: V4JobResponse, missing: Bool
                            do {
                                response = try await user.client.json(V4JobResponse.self, path: "v1/jobs/" + saved.jobID)
                                missing = false
                            } catch V4IntegrationError.server(404) {
                                response = .init(job_id: saved.jobID, day_revision_id: saved.revisionID,
                                    status: "failed", result: nil, publish: nil)
                                missing = true
                            }
                            guard self.generation == operation, self.user === user else { throw CancellationError() }
                            let status = try await user.repository.accept(response, expected: saved)
                            return .init(status: status, missingRemoteJob: missing)
                        }, onResult: { saved, result in
                            self.refresh += 1
                            if result.status == "failed", self.failure == nil {
                                self.failure = result.missingRemoteJob ?
                                    "云端找不到任务 \(saved.jobID)。任务记录和此前成功的日记已保留，可重试处理。" :
                                    "云端任务失败。任务编号 \(saved.jobID)。任务记录和此前成功的日记已保留。"
                                self.retryTarget = .job(saved.jobID)
                                self.notifiedFailures.insert(saved.jobID)
                            }
                        }, onProtocolFailure: { saved in
                            self.blockedPollingJobs.insert(saved.jobID)
                            self.showPollingBlock(saved)
                        })
                    try await user.refreshMemory(chinese: self.preferences.snapshot.language == .simplifiedChinese)
                    guard self.generation == operation else { return }
                    self.refresh += 1; attempts = 0
                    user.scheduleRecaps(onChanged: { [weak self] in
                        guard let self, self.generation == operation else { return }
                        self.refresh += 1
                    }, onFailure: { [weak self] error in
                        guard let self, self.generation == operation else { return }
                        if case V4IntegrationError.unauthorized = error { self.handle(error, operation: operation) }
                        else {
                            guard self.failure == nil else { return }
                            self.failure = "篇章已保存，但每日回顾暂未生成。已有内容不受影响，稍后重新打开 App 会重试。"
                            self.retryTarget = .recap
                        }
                    })
                    let remaining = try await user.repository.revisions().filter { ["pending", "processing"].contains($0.status) }
                    do {
                        if !self.submissionPaused && remaining.count < 2 && user.canSubmit && (user.hasIntents || user.hasPrepared) {
                            try await user.verifyBackendReady()
                        }
                        guard self.generation == operation else { return }
                        if !self.submissionPaused && remaining.count < 2 && user.canSubmit && user.hasIntents {
                            self.preparingImport = true
                            do {
                                if let notice = try await user.prepareNextIntent(), self.generation == operation {
                                    self.failure = notice; self.retryTarget = .queue
                                }
                            }
                            catch { if self.generation == operation { self.preparingImport = false }; throw error }
                            guard self.generation == operation else { return }
                            self.preparingImport = false
                        }
                        if !self.submissionPaused && remaining.count < 2 && user.canSubmit { try await user.dispatchPrepared() }
                    } catch {
                        // A rejected new input must not stop polling jobs that
                        // already exist. Keep its exact input for explicit retry.
                        guard self.generation == operation, self.user === user else { return }
                        guard V4JobPollingPass.pausesOnlySubmission(error) else { throw error }
                        self.submissionPaused = true
                        self.handle(error, operation: operation)
                    }
                    guard self.generation == operation else { return }
                    self.refresh += 1
                    let active = try await user.repository.revisions().filter { ["pending", "processing"].contains($0.status) }
                    guard self.generation == operation, self.user === user else { return }
                    if V4JobPollingPass.canFinish(active: active, blocked: self.blockedPollingJobs,
                        hasQueuedInput: user.hasPrepared || user.hasIntents,
                        submissionPaused: self.submissionPaused) {
                        if let saved = active.first(where: { self.blockedPollingJobs.contains($0.jobID) }) { self.showPollingBlock(saved) }
                        try await self.surfaceRecoverableFailure(user, operation: operation)
                        return
                    }
                } catch is CancellationError { return }
                catch {
                    self.handle(error, operation: operation)
                    if case let V4IntegrationError.rateLimited(seconds) = error {
                        do { try user.deferSubmission(seconds: seconds) }
                        catch { self.handle(error, operation: operation); return }
                    }
                    if case V4IntegrationError.backendUnavailable = error {
                        do { try user.deferSubmission(seconds: 15) }
                        catch { self.handle(error, operation: operation); return }
                    }
                    if case V4IntegrationError.unauthorized = error { return }
                    if case V4IntegrationError.unavailableModel = error { return }
                    if case V4IntegrationError.resourceLimit = error { return }
                    if case V4IntegrationError.invalidResponse = error { return }
                    if case V4IntegrationError.incompatibleBackend = error { return }
                    if case let V4IntegrationError.server(status) = error,
                       [400, 403, 404, 409, 413, 422].contains(status) { return }
                    attempts += 1
                }
                let wait = !user.canSubmit && !cloudWorkActive ? user.submissionWait : Double(min(60, 3 + attempts * 5))
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
        }
    }
    func resume() {
        guard let user else { return }
        let operation = generation
        Task {
            guard generation == operation, self.user === user else { return }
            do { try await drainImportRegistration(user) }
            catch is CancellationError { return }
            catch { handle(error, operation: operation) }
            guard generation == operation, self.user === user else { return }
            startRunner(user)
        }
    }
    func displayLanguageChanged() async {
        guard let user else { return }
        let operation = generation
        do {
            try await user.refreshMemory(chinese: preferences.snapshot.language == .simplifiedChinese)
            guard generation == operation else { return }
            refresh += 1
        } catch { handle(error, operation: operation) }
    }
    func retry() async {
        guard !accountDeletionInProgress, !accountDeletionBlocked else { return }
        guard let user else { return }
        let operation = generation, requestedTarget = retryTarget
        do {
            switch retryTarget {
            case .queue:
                try await drainImportRegistration(user)
                guard generation == operation, self.user === user else { return }
                if try user.retryBlockedIntent() { refresh += 1 }
                submissionPaused = false
            case let .job(jobID):
                guard let failed = try await user.repository.revisions().first(where: { $0.jobID == jobID && $0.status == "failed" }) else {
                    throw V4IntegrationError.invalidResponse
                }
                guard generation == operation else { return }
                try await user.retryFailedRevision(failed)
                guard generation == operation, self.user === user else { return }
                submissionPaused = false
            case let .pollJob(jobID):
                // The remote outcome is unknown. Query the same job again;
                // do not regenerate its inputs or submit a replacement task.
                blockedPollingJobs.remove(jobID)
            case .recap:
                try await user.allowRecapRetry()
            }
            guard generation == operation else { return }
            failure = nil; startRunner(user)
        } catch {
            handle(error, operation: operation)
            if generation == operation, self.user === user { retryTarget = requestedTarget }
        }
    }
    private func showPollingBlock(_ saved: V4SavedRevision) {
        guard failure == nil else { return }
        failure = "\(saved.day) 的任务返回数据异常，已单独暂停查询。任务编号 \(saved.jobID)。原记录已保留，其他任务继续；重试会查询原任务，不会重新生成。"
        retryTarget = .pollJob(saved.jobID)
    }
    private func surfaceRecoverableFailure(_ user: V4NativeUser, operation: UUID) async throws {
        guard generation == operation, self.user === user, failure == nil,
              !accountDeletionInProgress, !accountDeletionBlocked else { return }
        let saved = try await user.recoverableFailure(excludingJobIDs: notifiedFailures)
        guard generation == operation, self.user === user, failure == nil, let saved else { return }
        notifiedFailures.insert(saved.jobID)
        retryTarget = .job(saved.jobID)
        failure = "\(saved.day) 的云端任务尚未成功。任务编号 \(saved.jobID)。任务记录和此前成功的日记已保留，可重试处理。"
    }
    private func handle(_ error: Error, operation: UUID) {
        guard generation == operation else { return }
        retryTarget = .queue
        switch error {
        case is V4AccountDeletionService.Failure:
            failure = "账号删除或本机清理尚未完成。恢复记录已保留，未取得明确确认前不会继续上传，也不会自动清除其他账号资料。"
        case V4IntegrationError.unauthorized:
            // An older response must never erase a newer login, even for the
            // same scope. A generation pins the exact restored credential.
            guard let expected = generationCredential else { return }
            do {
                let removed = try client.vault.remove(ifMatching: expected)
                if !removed, let replacement = try client.vault.read() {
                    if identity.session?.scopeID == replacement.scope {
                        Task { [weak self] in
                            guard let self, self.generation == operation else { return }
                            await self.switchAccount()
                        }
                    }
                    return
                }
            } catch { failure = "登录凭据暂时无法读取，请稍后重试。"; return }
            identity.sessionDidExpire(); failure = nil
        case V4IntegrationError.unavailableModel: failure = "MobileCLIP 模型或原生推理依赖未安装，尚未上传素材。请按集成说明完成依赖安装。"
        case V4IntegrationError.resourceLimit: failure = "本次素材超过云端单任务的安全容量，尚未截断或丢弃素材。需要分批处理支持。"
        case V4IntegrationError.invalidLocalMedia: failure = "本机素材缺失、已改变或无法解码。该日输入已保留，请检查素材后重试。"
        case V4IntegrationError.invalidResponse: failure = "服务器返回的数据不完整或与当前任务不匹配，已暂停处理。原素材和任务记录已保留，请核对接口版本后重试。"
        case V4IntegrationError.rateLimited:
            failure = "已达到服务器当前的处理或上传限额。请求已保留，将按服务器允许的时间继续，已有任务仍会查询。"
        case let V4IntegrationError.backendUnavailable(components):
            failure = "云端暂未就绪（\(components.joined(separator: "、"))）。素材已保留，将稍后重试；已有任务仍会查询。"
        case V4IntegrationError.incompatibleBackend:
            failure = "当前云端算法或素材容量协议与此版本不兼容，需要同时部署匹配的 BFF、worker 和 V08 算法。原素材和待提交请求已保留。"
        case let V4IntegrationError.server(status) where [400, 403, 404, 409, 413, 422].contains(status):
            failure = "服务器未接受本次请求（HTTP \(status)）。原素材和待提交请求已保留，请核对接口版本、权限和容量后重试。"
        default: failure = "连接或处理未完成。已保存的任务会保留，恢复网络后继续。"
        }
    }
    private func deletionService(scope: String) throws -> V4AccountDeletionService {
        if let saved = accountDeletionServices[scope] { return saved }
        let service = try V4AccountDeletionService.live(scope: scope, client: client)
        accountDeletionServices[scope] = service
        return service
    }
    private func waitForRegistration(_ operation: UUID) async {
        guard (registrationWork[operation] ?? 0) > 0 else { return }
        await withCheckedContinuation { continuation in
            registrationWaiters[operation, default: []].append(continuation)
        }
    }
    /// Service commands only; no frozen page action invokes either method.
    func prepareAccountDeletion() async throws -> V4AccountDeletionService.Confirmation {
        guard let user, !accountDeletionInProgress, !preparingImport,
              (registrationWork[generation] ?? 0) == 0,
              !user.model.isImporting, !user.importRegistration.isDraining else { throw V4AccountDeletionService.Failure.busy }
        return try await user.accountDeletion.prepare()
    }
    /// Retry only a server-confirmed local cleanup; never sends DELETE.
    func resumeAccountDeletionCleanup() async throws {
        guard let user, !accountDeletionInProgress, !preparingImport,
              (registrationWork[generation] ?? 0) == 0,
              !user.model.isImporting, !user.importRegistration.isDraining else {
            throw V4AccountDeletionService.Failure.busy
        }
        let operation = generation
        accountDeletionInProgress = true
        defer { if generation == operation { accountDeletionInProgress = false } }
        let running = runner
        running?.cancel()
        await running?.value
        guard generation == operation, self.user === user else { throw CancellationError() }
        runner = nil
        await user.suspendBackgroundWork()
        guard generation == operation, self.user === user else { throw CancellationError() }
        do {
            let fromProof = try await user.accountDeletion.recoverUnconfirmedDeletion()
            let fromLocal = try await user.accountDeletion.recoverConfirmedCleanup()
            let recovered = fromProof || fromLocal
            guard generation == operation, self.user === user else { return }
            guard recovered else { throw V4AccountDeletionService.Failure.unconfirmedServerResult }
            accountDeletionBlocked = false; accountDeletionInProgress = false
            self.user = nil; preferences = signedOutPreferences; refresh += 1
            if (try client.vault.read()) == nil { identity.cancelAuthentication() }
            else { await switchAccount() }
        } catch {
            guard generation == operation, self.user === user else { throw error }
            accountDeletionBlocked = (try? await user.accountDeletion.blocksLocalWork()) ?? true
            if !accountDeletionBlocked {
                await user.resumeBackgroundWork()
                accountDeletionInProgress = false
                startRunner(user)
            }
            throw error
        }
    }
    func confirmAccountDeletion(_ ticket: V4AccountDeletionService.Confirmation) async throws {
        guard let user, user.scope == ticket.scope, !accountDeletionInProgress, !preparingImport,
              (registrationWork[generation] ?? 0) == 0,
              !user.model.isImporting, !user.importRegistration.isDraining else { throw V4AccountDeletionService.Failure.busy }
        let operation = generation
        accountDeletionInProgress = true
        defer { if generation == operation { accountDeletionInProgress = false } }
        let running = runner
        running?.cancel()
        await running?.value
        guard generation == operation, self.user === user else { throw CancellationError() }
        runner = nil
        await user.suspendBackgroundWork()
        guard generation == operation, self.user === user else { throw CancellationError() }
        do {
            try await user.accountDeletion.confirm(ticket)
            guard generation == operation, self.user === user else { return }
            accountDeletionBlocked = false; accountDeletionInProgress = false
            self.user = nil; preferences = signedOutPreferences; refresh += 1
            if (try client.vault.read()) == nil { identity.cancelAuthentication() }
            else { await switchAccount() }
        } catch {
            guard generation == operation, self.user === user else { throw error }
            accountDeletionBlocked = (try? await user.accountDeletion.blocksLocalWork()) ?? true
            accountDeletionInProgress = false
            if !accountDeletionBlocked {
                await user.resumeBackgroundWork()
                startRunner(user)
            }
            throw error
        }
    }
}

@MainActor final class V4NativeUser {
    let scope: String
    let client: V4BFFClient
    let model: DiaryOneAppModel
    let raw: FileRawAssetStore
    let repository: V4ChapterRepository
    let importRegistration: V4ImportRegistration
    let importCommitRoot: URL
    let shares: V4ShareArtifactService
    let displayPreferences: LocalDisplayPreferencesStore
    let accountDeletion: V4AccountDeletionService
    var services: V4BackendServices { .init(client: client) }
    private var backendEditor = V4ChapterEditor.product
    private var backendReadyUntil = Date.distantPast
    func verifyBackendReady() async throws {
        guard Date() >= backendReadyUntil else { return }
        let ready = try await services.readiness()
        let missing = ["database", "storage", "algorithm", "worker"].filter { ready.checks[$0] != true }
        guard ready.status == "ready", missing.isEmpty else {
            throw V4IntegrationError.backendUnavailable(missing.isEmpty ? ["readiness"] : missing)
        }
        let health = try await services.health()
        guard let editor = health.editor, health.supportsNativeUploadCapacity else { throw V4IntegrationError.incompatibleBackend }
        backendEditor = editor
        backendReadyUntil = Date().addingTimeInterval(15)
    }
    let builder: V4EvidenceBuilder
    private let local: ProductDependencies
    private let recaps: V4DailyRecapService
    private var recapTask: Task<Void, Never>?
    private var memory = V4MemoryRepository.empty
    var dependencies: ProductDependencies {
        ProductDependencies(diaryRepository: repository, memoryRepository: memory,
            accountRepository: V4AccountRepository(), deviceGateway: local.deviceGateway,
            localProfileStore: V4LocalProfileStore(underlying: local.localProfileStore), detailRepository: repository,
            userStoryStore: local.userStoryStore, searchSource: repository, searchScopeID: "DiaryOneNative-" + scope)
    }
    private let pendingRoot: URL
    private let intentRoot: URL
    private let backoffURL: URL
    private var submissionResumeAt = Date.distantPast
    private struct Backoff: Codable { let scope: String; let resumeAt: Date }
    var canSubmit: Bool { Date() >= submissionResumeAt }
    var submissionWait: Double { min(60, max(3, submissionResumeAt.timeIntervalSinceNow)) }
    func deferSubmission(seconds: TimeInterval) throws {
        submissionResumeAt = max(submissionResumeAt, Date().addingTimeInterval(min(86400, max(1, seconds))))
        try FileManager.default.createDirectory(at: backoffURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Backoff(scope: scope, resumeAt: submissionResumeAt)).write(to: backoffURL,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private struct ImportIntent: Codable, Sendable {
        let scope: String; let assets: [RawAsset]; let revisionID: String; let sessionID: String
        var blockedReason: String? = nil
    }
    init(scope: String, client: V4BFFClient, initialDisplay: LocalDisplayPreferences? = nil,
         accountDeletionService: V4AccountDeletionService? = nil) {
        self.scope = scope
        let scopedClient = try! client.scoped(to: scope)
        self.client = scopedClient
        accountDeletion = accountDeletionService ?? (try! V4AccountDeletionService.live(scope: scope, client: scopedClient))
        let namespace = "DiaryOneNative-" + scope
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: namespace)
        let displayFile = base.appendingPathComponent("Preferences/display.json")
        let scopedDisplay = LocalDisplayPreferencesStore(fileURL: displayFile)
        if !FileManager.default.fileExists(atPath: displayFile.path), let initialDisplay {
            _ = scopedDisplay.selectAppearance(initialDisplay.appearance)
            _ = scopedDisplay.selectLanguage(initialDisplay.language)
        }
        displayPreferences = scopedDisplay
        importCommitRoot = base.appendingPathComponent("RawAssets")
        importRegistration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("ImportRegistration.json"))
        builder = V4EvidenceBuilder(model: V4MobileCLIP(),
            featureCache: V4FeatureCache(root: base.appendingPathComponent("FeatureCache")))
        pendingRoot = base.appendingPathComponent("PreparedUploads")
        intentRoot = base.appendingPathComponent("ImportIntents")
        backoffURL = base.appendingPathComponent("SubmissionBackoff.json")
        let rawStore = FileRawAssetStore(rootURL: base.appendingPathComponent("RawAssets"))
        raw = rawStore
        let localDependencies = ProductDependencies.archiveBacked(storageNamespace: namespace)
        local = localDependencies
        let recapService = V4DailyRecapService(root: base.appendingPathComponent("DailyRecaps"), client: scopedClient)
        recaps = recapService
        let chapterRepository = V4ChapterRepository(root: base.appendingPathComponent("CloudRevisions"), scope: scope,
            notes: localDependencies.userStoryStore, recaps: recapService, preparationRoot: base.appendingPathComponent("ImportIntents"),
            bundledAlbum: V4BundledAlbum.load(for: scope))
        repository = chapterRepository
        shares = V4ShareArtifactService(scope: scope, root: base.appendingPathComponent("ShareArtifacts"),
            rawRoot: base.appendingPathComponent("RawAssets"), store: rawStore,
            repository: chapterRepository, client: scopedClient)
        model = .live(storageNamespace: namespace, preferencesSuiteName: "com.nexleap.diaryone." + scope)
        if let data = try? Data(contentsOf: backoffURL),
           let saved = try? JSONDecoder().decode(Backoff.self, from: data), saved.scope == scope {
            submissionResumeAt = min(saved.resumeAt, Date().addingTimeInterval(86400))
        }
    }
    func suspendBackgroundWork() async {
        let active = recapTask
        active?.cancel()
        await active?.value
        recapTask = nil
        await shares.suspendAndWait()
        await repository.suspendAndWait()
    }
    func resumeBackgroundWork() async {
        await repository.resume()
        await shares.resume()
    }
    func allowRecapRetry() async throws { try await recaps.allowRetry() }
    func scheduleRecaps(onChanged: @escaping @MainActor () -> Void, onFailure: @escaping @MainActor (Error) -> Void) {
        guard recapTask == nil else { return }
        recapTask = Task {
            defer { recapTask = nil }
            do {
                let revisions = try await repository.acceptedRevisions()
                if try await recaps.renderMissing(revisions) { try Task.checkCancellation(); onChanged() }
            } catch is CancellationError { return }
            catch { guard !Task.isCancelled else { return }; onChanged(); onFailure(error) }
        }
    }
    func refreshMemory(chinese: Bool) async throws {
        let accepted = try await repository.acceptedRevisions()
        let snapshot = try await raw.snapshot()
        var urls: [UUID: URL] = [:]
        for asset in snapshot.assets where asset.source == .diaryOneManual {
            urls[asset.id] = try await raw.mediaURL(for: asset)
        }
        memory = .build(revisions: accepted, assets: snapshot.assets, urls: urls, chinese: chinese)
    }
    var hasPrepared: Bool {
        ((try? FileManager.default.contentsOfDirectory(at: pendingRoot, includingPropertiesForKeys: nil)) ?? []).contains { $0.pathExtension == "json" }
    }
    var hasIntents: Bool {
        ((try? FileManager.default.contentsOfDirectory(at: intentRoot, includingPropertiesForKeys: nil)) ?? []).contains { $0.pathExtension == "json" }
    }
    func recoverableFailure(excludingJobIDs: Set<String>) async throws -> V4SavedRevision? {
        let revisions = try await repository.revisions()
        var localDays = Set<String>()
        if FileManager.default.fileExists(atPath: intentRoot.path) {
            struct Header: Decodable { let scope: String; let revisionID: String }
            for file in try FileManager.default.contentsOfDirectory(at: intentRoot, includingPropertiesForKeys: nil)
                where ["json", "blocked"].contains(file.pathExtension) {
                let header = try JSONDecoder().decode(Header.self, from: Data(contentsOf: file))
                guard header.scope == scope, UUID(uuidString: header.revisionID) != nil else {
                    throw V4IntegrationError.invalidResponse
                }
                let day = file.deletingPathExtension().lastPathComponent
                guard LocalDay(rawValue: day).date(in: .current) != nil else { throw V4IntegrationError.invalidResponse }
                if !revisions.contains(where: { $0.revisionID == header.revisionID }) { localDays.insert(day) }
            }
        }
        return try V4JobRecovery.latestFailure(in: revisions, scope: scope,
            localPendingDays: localDays, excludingJobIDs: excludingJobIDs)
    }
    func retryFailedRevision(_ failed: V4SavedRevision) async throws {
        guard failed.scope == scope, failed.status == "failed",
              LocalDay(rawValue: failed.day).date(in: .current) != nil,
              !failed.day.contains("/"), !failed.day.contains("\\") else { throw V4IntegrationError.invalidResponse }
        let revisions = try await repository.revisions()
        // A later import or an existing replacement already owns this date.
        // Retrying an older failure must not overwrite its durable input.
        guard !revisions.contains(where: { $0.day == failed.day &&
            (["pending", "processing"].contains($0.status) || ($0.status == "succeeded" && $0.createdAt > failed.createdAt)) }) else { return }
        guard let candidate = try V4JobRecovery.latestFailure(in: revisions.filter { $0.day == failed.day }, scope: scope,
            localPendingDays: []),
              candidate.revisionID == failed.revisionID else { return }
        // An already-submitted marker may survive a crash. It must not turn
        // the existing Retry action into a no-op. Never replace new input.
        for ext in ["json", "blocked"] {
            let file = intentRoot.appendingPathComponent(failed.day + "." + ext)
            if FileManager.default.fileExists(atPath: file.path) {
                let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
                guard current.scope == scope else { throw V4IntegrationError.unauthorized }
                guard revisions.contains(where: { $0.revisionID == current.revisionID && $0.day == failed.day }) else { return }
            }
        }
        guard !failed.assets.isEmpty, failed.assets.allSatisfy({ $0.localDay.rawValue == failed.day }) else {
            throw V4IntegrationError.invalidResponse
        }
        // No suspension between checking the markers and committing the new
        // intent: another MainActor import cannot replace them in that gap.
        let intent = ImportIntent(scope: scope, assets: failed.assets,
            revisionID: UUID().uuidString.lowercased(), sessionID: UUID().uuidString.lowercased())
        try FileManager.default.createDirectory(at: intentRoot, withIntermediateDirectories: true)
        var folder = intentRoot, values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(intent).write(to: intentRoot.appendingPathComponent(failed.day + ".json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let blocked = intentRoot.appendingPathComponent(failed.day + ".blocked")
        if FileManager.default.fileExists(atPath: blocked.path) { try FileManager.default.removeItem(at: blocked) }
    }
    func persistRegisteredIntent(_ assets: [RawAsset], revisionID: String) async throws -> Bool {
        guard UUID(uuidString: revisionID) != nil, let day = assets.first?.localDay,
              Set(assets.map(\.localDay)) == Set([day]), day.rawValue.count == 10,
              day.date(in: .current) != nil, !day.rawValue.contains("/"), !day.rawValue.contains("\\")
        else { throw V4IntegrationError.invalidResponse }
        if let recorded = try await repository.revisions().first(where: { $0.revisionID == revisionID }) {
            return recorded.assets == assets
        }
        let preparedFile = pendingRoot.appendingPathComponent(revisionID + ".json")
        if FileManager.default.fileExists(atPath: preparedFile.path) {
            let prepared = try JSONDecoder().decode(V4PreparedUpload.self, from: Data(contentsOf: preparedFile))
            guard prepared.scope == scope else { throw V4IntegrationError.unauthorized }
            return prepared.assets == assets
        }
        for ext in ["json", "blocked"] {
            let file = intentRoot.appendingPathComponent(day.rawValue + "." + ext)
            if FileManager.default.fileExists(atPath: file.path) {
                let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
                guard current.scope == scope else { throw V4IntegrationError.unauthorized }
                if current.assets == assets { return true }
                if current.revisionID == revisionID { return false }
            }
        }
        try await persistIntent(assets, revisionID: revisionID)
        return true
    }
    func persistIntent(_ assets: [RawAsset], revisionID: String = UUID().uuidString.lowercased()) async throws {
        guard let day = assets.first?.localDay, Set(assets.map(\.localDay)) == Set([day]),
              day.date(in: .current) != nil, !day.rawValue.contains("/"), UUID(uuidString: revisionID) != nil else { throw V4IntegrationError.invalidResponse }
        let root = intentRoot, value = ImportIntent(scope: scope, assets: assets,
            revisionID: revisionID, sessionID: UUID().uuidString.lowercased())
        try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var folder = root, values = URLResourceValues(); values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try JSONEncoder().encode(value).write(to: root.appendingPathComponent(day.rawValue + ".json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let blocked = root.appendingPathComponent(day.rawValue + ".blocked")
            if FileManager.default.fileExists(atPath: blocked.path) { try FileManager.default.removeItem(at: blocked) }
        }.value
    }
    private func removeIntentIfCurrent(day: String, revisionID: String) throws {
        let file = intentRoot.appendingPathComponent(day + ".json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
        guard current.scope == scope else { throw V4IntegrationError.unauthorized }
        if current.revisionID == revisionID { try FileManager.default.removeItem(at: file) }
    }
    func blockedNotice() throws -> String? {
        guard FileManager.default.fileExists(atPath: intentRoot.path) else { return nil }
        let files = try FileManager.default.contentsOfDirectory(at: intentRoot, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "blocked" }
        guard !files.isEmpty else { return nil }
        return "有 \(files.count) 个日期的素材处理已暂停。全部原素材已保留，可重试；其他日期继续处理。"
    }
    func retryBlockedIntent() throws -> Bool {
        guard FileManager.default.fileExists(atPath: intentRoot.path) else { return false }
        let files = try FileManager.default.contentsOfDirectory(at: intentRoot, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "blocked" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            let intent = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
            guard intent.scope == scope else { throw V4IntegrationError.unauthorized }
            let day = file.deletingPathExtension().lastPathComponent
            guard LocalDay(rawValue: day).date(in: .current) != nil else { throw V4IntegrationError.invalidResponse }
            let active = intentRoot.appendingPathComponent(day + ".json")
            guard !FileManager.default.fileExists(atPath: active.path) else { continue }
            try FileManager.default.moveItem(at: file, to: active)
            return true
        }
        return false
    }
    func prepareNextIntent() async throws -> String? {
        guard FileManager.default.fileExists(atPath: intentRoot.path) else { return nil }
        let files = try FileManager.default.contentsOfDirectory(at: intentRoot, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard let file = files.first else { return nil }
        let intent = try await Task.detached(priority: .utility) {
            try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
        }.value
        guard intent.scope == scope else { throw V4IntegrationError.unauthorized }
        guard UUID(uuidString: intent.revisionID) != nil else { throw V4IntegrationError.invalidResponse }
        let day = file.deletingPathExtension().lastPathComponent
        guard LocalDay(rawValue: day).date(in: .current) != nil else { throw V4IntegrationError.invalidResponse }
        let ready = pendingRoot.appendingPathComponent(intent.revisionID + ".json")
        if try await repository.revisions().contains(where: { $0.revisionID == intent.revisionID }) {
            // Crash after saving the server job but before local queue cleanup.
            // Do not regenerate a different manifest under the submitted ID.
            try removeIntentIfCurrent(day: day, revisionID: intent.revisionID)
            if FileManager.default.fileExists(atPath: ready.path) { try FileManager.default.removeItem(at: ready) }
            return nil
        }
        if FileManager.default.fileExists(atPath: ready.path) {
            return nil
        }
        do {
            let prepared = try await builder.prepare(assets: intent.assets, store: raw, scope: scope,
                revisionID: intent.revisionID, sessionID: intent.sessionID, editor: backendEditor)
            try Task.checkCancellation()
            guard try intentIsCurrent(intent, day: day) else { return nil }
            try await persist(prepared)
            // Persistence awaits disk work. A newer import can replace this
            // date while it runs; the dispatcher independently checks again.
            _ = try discardUnsentIfSuperseded(prepared, file: ready)
            // Keep the intent until the server job is durably recorded. The
            // existing UI can display Preparing during extraction and upload.
            return nil
        } catch V4IntegrationError.resourceLimit {
            guard try parkIntent(intent, day: day, reason: "CAPACITY_EXCEEDED") else { return nil }
            return "\(day) 的素材超过单任务容量，已暂停该日处理，未截断或丢弃素材。其他日期继续处理。"
        } catch V4IntegrationError.invalidLocalMedia {
            guard try parkIntent(intent, day: day, reason: "INVALID_LOCAL_MEDIA") else { return nil }
            return "\(day) 的本机素材缺失、已改变或无法解码，已暂停该日处理并保留输入。其他日期继续处理；请检查素材后重试。"
        }
    }
    private func intentIsCurrent(_ intent: ImportIntent, day: String) throws -> Bool {
        let file = intentRoot.appendingPathComponent(day + ".json")
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
        guard current.scope == scope else { throw V4IntegrationError.unauthorized }
        return current.revisionID == intent.revisionID && current.sessionID == intent.sessionID
            && current.assets == intent.assets
    }
    private func discardUnsentIfSuperseded(_ prepared: V4PreparedUpload, file: URL) throws -> Bool {
        guard prepared.submissionAttempted == false else { return false }
        for ext in ["json", "blocked"] {
            let path = intentRoot.appendingPathComponent(prepared.day + "." + ext)
            guard FileManager.default.fileExists(atPath: path.path) else { continue }
            let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: path))
            guard current.scope == scope else { throw V4IntegrationError.unauthorized }
            guard UUID(uuidString: current.revisionID) != nil,
                  current.assets.allSatisfy({ $0.localDay.rawValue == prepared.day }) else {
                throw V4IntegrationError.invalidResponse
            }
            // A same-ID mismatch is corruption, not permission to replace an
            // exact request. Preserve it and report the conflict.
            if current.revisionID == prepared.revisionID {
                guard current.sessionID == prepared.sessionID, current.assets == prepared.assets else {
                    throw V4IntegrationError.invalidResponse
                }
                return false
            }
            // Prove the replacement retains every original input. A differing
            // UUID alone does not establish ordering or authorize losing media.
            guard Set(current.assets).isSuperset(of: Set(prepared.assets)) else { return false }
            try FileManager.default.removeItem(at: file)
            return true
        }
        return false
    }
    private func parkIntent(_ intent: ImportIntent, day: String, reason: String) throws -> Bool {
        let file = intentRoot.appendingPathComponent(day + ".json")
        // A new import may have replaced this date while extraction awaited.
        // Never park or remove that newer input on behalf of an older attempt.
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let current = try JSONDecoder().decode(ImportIntent.self, from: Data(contentsOf: file))
        guard current.scope == scope else { throw V4IntegrationError.unauthorized }
        guard current.revisionID == intent.revisionID else { return false }
        var blocked = current; blocked.blockedReason = reason
        try JSONEncoder().encode(blocked).write(to: intentRoot.appendingPathComponent(day + ".blocked"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try removeIntentIfCurrent(day: day, revisionID: intent.revisionID)
        return true
    }
    func persist(_ prepared: V4PreparedUpload) async throws {
        guard prepared.scope == scope, UUID(uuidString: prepared.revisionID) != nil else { throw V4IntegrationError.unauthorized }
        let root = pendingRoot
        try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var folder = root, values = URLResourceValues(); values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try JSONEncoder().encode(prepared).write(to: root.appendingPathComponent(prepared.revisionID + ".json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }.value
    }
    func dispatchPrepared() async throws {
        guard FileManager.default.fileExists(atPath: pendingRoot.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(at: pendingRoot, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files.prefix(1) {
            try Task.checkCancellation()
            var prepared = try await Task.detached(priority: .utility) {
                try JSONDecoder().decode(V4PreparedUpload.self, from: Data(contentsOf: file))
            }.value
            guard prepared.scope == scope, file.lastPathComponent == prepared.revisionID + ".json" else { throw V4IntegrationError.unauthorized }
            guard prepared.day.count == 10, !prepared.day.contains("/"), !prepared.day.contains("\\"),
                  LocalDay(rawValue: prepared.day).date(in: .current) != nil,
                  UUID(uuidString: prepared.revisionID) != nil else { throw V4IntegrationError.invalidResponse }
            // The app may have stopped after recording the job but before
            // removing this file. Never overwrite an accepted result with a
            // second local pending envelope when replaying that leftover file.
            if let recorded = try await repository.revisions().first(where: { $0.revisionID == prepared.revisionID }) {
                guard recorded.scope == scope, recorded.day == prepared.day,
                      recorded.sessionID == prepared.sessionID,
                      recorded.manifestSHA256 == prepared.manifestSHA256 else { throw V4IntegrationError.invalidResponse }
                try removeIntentIfCurrent(day: prepared.day, revisionID: prepared.revisionID)
                try FileManager.default.removeItem(at: file)
                return
            }
            if try discardUnsentIfSuperseded(prepared, file: file) { return }
            // Pre-fix drafts used evidence/<asset>/frame.jpg. BFF rejects those
            // before creating a job. Repair only that known unsendable shape;
            // ordinary lost-response retries keep their original exact bytes.
            if let manifest = prepared.parts.first(where: { $0.name == "manifest" }),
               let payload = try JSONSerialization.jsonObject(with: manifest.data) as? [String: Any],
               let assets = payload["assets"] as? [[String: Any]],
               assets.flatMap({ $0["frames"] as? [[String: Any]] ?? [] })
                .contains(where: { ($0["relative_path"] as? String)?.hasPrefix("evidence/") == true }) {
                prepared = try await builder.prepare(assets: prepared.assets, store: raw, scope: scope,
                    revisionID: prepared.revisionID, sessionID: prepared.sessionID, editor: backendEditor)
                try await persist(prepared)
            }
            // Persist exact request before POST. Lost responses reuse the same
            // revision and bytes, relying on BFF's owner + fingerprint check.
            if backendEditor == .direct {
                let images = prepared.parts.filter { $0.mime == "image/jpeg" }
                guard images.count <= backendEditor.maxFrames,
                      images.reduce(0, { $0 + $1.data.count }) <= backendEditor.maxEvidenceBytes else {
                    throw V4IntegrationError.resourceLimit
                }
            }
            if prepared.submissionAttempted == false {
                // Recheck after any repair that awaited feature extraction.
                if try discardUnsentIfSuperseded(prepared, file: file) { return }
                prepared.submissionEditor = backendEditor
                prepared.submissionAttempted = true
                try await persist(prepared)
            }
            try Task.checkCancellation()
            let binding = prepared.submissionEditor == .direct ? try prepared.directInput() : nil
            let job = try await client.submit(prepared.multipart, maximumBytes: backendEditor.maxRequestBytes)
            guard job.revisionID == prepared.revisionID, UUID(uuidString: job.jobID) != nil else { throw V4IntegrationError.invalidResponse }
            try await repository.save(.init(scope: scope, day: prepared.day, revisionID: prepared.revisionID,
                jobID: job.jobID, sessionID: prepared.sessionID, manifestSHA256: prepared.manifestSHA256, createdAt: prepared.createdAt, assets: prepared.assets,
                mediaURLs: prepared.mediaURLs, frameTimesMS: prepared.frameTimesMS, result: nil, status: "pending",
                submissionEditor: prepared.submissionEditor, videoDurationsMS: binding?.durations, directFrames: binding?.frames))
            try removeIntentIfCurrent(day: prepared.day, revisionID: prepared.revisionID)
            try FileManager.default.removeItem(at: file)
        }
    }
}

/// Composition only. Approved screens/components/design resources are reused.
@MainActor struct V4IntegratedRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var runtime = V4NativeRuntime()
    @State private var importing = false
    var body: some View {
        DiaryOneProductRootView(configuration: configuration)
            .onOpenURL { runtime.handleProviderURL($0) }
            .task(id: runtime.identity.session?.scopeID) { await runtime.switchAccount() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { runtime.resume() } }
            .onChange(of: runtime.preferences.snapshot.language) { _, _ in Task { await runtime.displayLanguageChanged() } }
            .onChange(of: runtime.identity.session?.scopeID) { _, _ in importing = false }
            .onChange(of: runtime.user?.model.productDataRevision) { _, _ in Task { await runtime.imported() } }
            .sheet(isPresented: $importing) {
                if let user = runtime.user {
                    InternalMaterialImportView(model: user.model, blocksLibraryChanges: runtime.importWork,
                        isChinese: runtime.preferences.snapshot.language == .simplifiedChinese)
                }
            }
            .alert("Diary One", isPresented: Binding(get: { runtime.failure != nil }, set: { if !$0 { runtime.failure = nil } })) {
                Button("Retry") { Task { await runtime.retry() } }
                Button("OK") { runtime.failure = nil }
            } message: { Text(runtime.failure ?? "") }
    }
    private var configuration: DiaryOneProductUIConfiguration {
        var value = DiaryOneProductUIConfiguration(dependencies: runtime.user?.dependencies ?? .archiveBacked(storageNamespace: "DiaryOneNativeSignedOut"),
            initialTab: .diary, onProfileHold: nil, dataRefreshToken: runtime.refresh,
            onImportMedia: { if runtime.canImportMedia { importing = true } }, displayPreferences: runtime.preferences)
        value.identity = runtime.identity
        return value
    }
}
#endif
