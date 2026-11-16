import Foundation

/// Internal research plumbing only. Caller must establish deployment identity and explicit
/// current upload/cost consent before invoking. No UI/factory/background job uses this yet.
struct ResearchSubmissionClient: Sendable {
    let transport: ResearchHTTPTransport
    let dispatches: FileResearchDispatchStore
    let results: FileResearchAttemptStore
    let adapter: X02V041ResearchAdapter

    func submitOnce(package: ResearchEvidencePackage, selectedIDs: [UUID], library: FileRawAssetStore,
                    configuration: ResearchServiceConfiguration) async throws -> X02ResearchAttempt {
        try Task.checkCancellation()
        // This historical synchronous health contract is R1-only. Adding R2 offline
        // types must not silently enable sending them through the old live route.
        guard adapter.revision == .r1, package.request.revision == .r1, results.revision == .r1 else {
            throw ResearchAdmissionError.invalid("legacy submission is restricted to R1")
        }
        if try await dispatches.load(manifestSHA256: package.request.manifestSHA256) != nil {
            throw ResearchTransportError.alreadySubmitted
        }
        let health = try ResearchServiceHealth.admit(await transport.perform(
            configuration.request(path: "health", method: "GET"), 64 * 1024))
        guard selectedIDs.count <= health.maximumAssets else { throw ResearchAdmissionError.invalid("server asset limit") }
        let payload = try await package.checkedPayload(selectedIDs: selectedIDs, store: library)
        let multipart = try ResearchMultipartBody.encode(payload)
        var request = configuration.request(path: "x02/v0.4.1/preview", method: "POST")
        request.httpBody = multipart.data
        request.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(String(multipart.data.count), forHTTPHeaderField: "Content-Length")
        try Task.checkCancellation()
        try await dispatches.claim(payload.request, endpoint: request.url!)
        // From here, even cancellation BEFORE socket dispatch conservatively remains unconfirmed.
        // There is no server cancel/resume/idempotency contract, so never auto-retry this POST.
        let response: ResearchHTTPResponse
        do {
            try Task.checkCancellation()
            response = try await transport.perform(request, 12 * 1024 * 1024)
        } catch { throw ResearchTransportError.outcomeUnconfirmed }
        let attempt: X02ResearchAttempt
        do {
            let data = try response.jsonBody(limit: 12 * 1024 * 1024)
            attempt = try adapter.admit(resultData: data, request: payload.request)
            let trace = try JSONDecoder().decode(ResearchJSONValue.self, from: data).required("trace")
            guard try trace.text("provider") == health.provider, try trace.text("model") == health.model else {
                throw ResearchTransportError.healthContract
            }
        } catch {
            try await dispatches.finish(manifestSHA256: payload.request.manifestSHA256,
                state: .responseRejected, httpStatus: response.status)
            if response.status != 200 { throw ResearchTransportError.http(response.status) }
            throw ResearchTransportError.responseRejected
        }
        do {
            try await results.append(attempt)
            try await dispatches.finish(manifestSHA256: payload.request.manifestSHA256,
                state: .admitted, httpStatus: response.status, attemptID: attempt.id)
        } catch { throw ResearchTransportError.localPersistenceUnconfirmed }
        return attempt
    }
}
