import Foundation
import SwiftUI

struct InternalDayResultView: View {
    let result: DiaryDayResult

    var body: some View {
        List {
            Section("Admission") {
                LabeledContent("Day", value: result.day.rawValue)
                LabeledContent("State", value: result.state.rawValue)
                LabeledContent("Pipeline", value: result.pipelineVersion)
                LabeledContent("Revision", value: result.revisionID)
                LabeledContent(
                    "Accepted",
                    value: result.acceptedAt.formatted(date: .abbreviated, time: .standard)
                )
            }

            Section("Counts") {
                LabeledContent("Moments", value: "\(result.moments.count)")
                LabeledContent("Chapters", value: "\(result.chapters.count)")
                LabeledContent("Ahas", value: "\(result.ahas.count)")
            }

            if let trace = result.stagedTrace {
                Section("X02 Staged Trace") {
                    Label("STAGED PREVIEW · NOT PRODUCTION", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    LabeledContent("Experiment", value: trace.experiment)
                    LabeledContent("Provider", value: trace.provider)
                    LabeledContent("Model", value: trace.model)
                    LabeledContent("Run", value: trace.runID)
                    LabeledContent("Requests", value: "\(trace.requestIDs.count)")
                    LabeledContent("Model calls", value: "\(trace.modelCalls)")
                    LabeledContent("Assets / Evidence", value: "\(trace.assetCount) / \(trace.evidenceFrameCount)")
                    LabeledContent("Tokens", value: "\(trace.inputTokens) in / \(trace.outputTokens) out")
                    LabeledContent("Model latency", value: String(format: "%.2f s", trace.latencySeconds))
                    LabeledContent("Total duration", value: String(format: "%.0f ms", trace.totalDurationMS))
                    LabeledContent("Estimated cost", value: String(format: "$%.6f", trace.estimatedCostUSD))
                    LabeledContent("S13", value: trace.s13Status)
                    LabeledContent("Decision trace SHA-256", value: trace.decisionTraceSHA256)
                    LabeledContent("Response SHA-256", value: trace.responseSHA256)
                }

                Section("X02 Stage Status") {
                    ForEach(trace.stageStatuses, id: \.stage) { stage in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stage.stage)
                                .font(.subheadline.monospaced())
                            Text(stage.status)
                            Text(stage.reasonCodes.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                }

                Section("X02 Stage Metrics") {
                    ForEach(trace.stageMetrics, id: \.stage) { metric in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(metric.stage)
                                .font(.subheadline.monospaced())
                            Text("\(metric.durationMS.formatted(.number.precision(.fractionLength(1)))) ms · \(metric.modelCalls) call(s)")
                            Text("\(metric.inputTokens) in / \(metric.outputTokens) out · $\(metric.estimatedCostUSD.formatted(.number.precision(.fractionLength(6))))")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                }
            }

            if let trace = result.researchTrace {
                Section("Historical X01 Trace") {
                    LabeledContent("Experiment", value: trace.experiment)
                    LabeledContent("Provider", value: trace.provider)
                    LabeledContent("Model", value: trace.model)
                    LabeledContent("Request", value: trace.requestID)
                    LabeledContent("Model calls", value: "\(trace.modelCalls)")
                    LabeledContent("Assets / Evidence", value: "\(trace.assetCount) / \(trace.evidenceFrameCount)")
                    LabeledContent("Model frames", value: "\(trace.modelFrameCount)")
                    LabeledContent("Tokens", value: "\(trace.inputTokens) in / \(trace.outputTokens) out")
                    LabeledContent("Latency", value: String(format: "%.2f s", trace.latencySeconds))
                    LabeledContent("Estimated cost", value: String(format: "$%.6f", trace.estimatedCostUSD))
                    LabeledContent("Admitted claims", value: "\(trace.admittedClaimCount)")
                    LabeledContent("Response SHA-256", value: trace.responseSHA256)
                }
            }

            ForEach(result.chapters) { chapter in
                Section {
                    LabeledContent("Time", value: chapter.timeLabel)
                    Text(chapter.story)
                        .textSelection(.enabled)
                    if !chapter.tagIDs.isEmpty {
                        LabeledContent("Tags", value: chapter.tagIDs.joined(separator: ", "))
                    }
                    LabeledContent("Moments", value: "\(chapter.momentIDs.count)")
                    if let confidence = chapter.confidence {
                        LabeledContent("Confidence", value: confidence.formatted(.number.precision(.fractionLength(2))))
                    }
                    if let support = chapter.evidenceSupport {
                        LabeledContent("Evidence support", value: support.rawValue)
                    }
                    if let media = chapter.selectedMedia {
                        LabeledContent("Selected preview media", value: "\(media.count)")
                        ForEach(media, id: \.rawAssetID) { item in
                            Text("\(item.role) · \(item.sourceMediaKind) · \(item.rawAssetID.uuidString)")
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    if let claims = chapter.groundedClaims {
                        ForEach(claims) { claim in
                            Text("\(claim.supportGrade.rawValue): \(claim.text)")
                                .font(.caption)
                                .textSelection(.enabled)
                        }
                    }
                    if let claims = chapter.claims {
                        ForEach(Array(claims.enumerated()), id: \.offset) { _, claim in
                            Text("\(claim.type.rawValue): \(claim.text)")
                                .font(.caption)
                                .textSelection(.enabled)
                        }
                    }
                    if let note = chapter.userNote, !note.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("My story")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(note)
                                .textSelection(.enabled)
                        }
                    }
                } header: {
                    Text(chapter.title)
                }
            }

            if !result.ahas.isEmpty {
                Section("Ahas") {
                    ForEach(result.ahas) { aha in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(aha.momentLine)
                                .textSelection(.enabled)
                            Text(aha.timeLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let confidence = aha.confidence {
                                Text("Confidence \(confidence.formatted(.number.precision(.fractionLength(2))))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let support = aha.evidenceSupport {
                                Text("Evidence support \(support.rawValue)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let selectedMedia = aha.selectedMedia?.first {
                                Text("\(selectedMedia.role) · \(selectedMedia.rawAssetID.uuidString)")
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }

            if !result.moments.isEmpty {
                Section("Moment Lineage") {
                    ForEach(result.moments) { moment in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(moment.id)
                                .font(.subheadline.monospaced())
                            Text("Raw asset: \(moment.rawAssetID.uuidString)")
                            Text("Media: \(moment.mediaKind.rawValue) · \(moment.mediaReference)")
                            if let rawAssetIDs = moment.rawAssetIDs, rawAssetIDs.count > 1 {
                                Text("All assets: \(rawAssetIDs.map(\.uuidString).joined(separator: ", "))")
                            }
                            if let roles = moment.roles {
                                Text("Roles: \(roles.joined(separator: ", "))")
                            }
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                }
            }

            if let observations = result.researchObservations, !observations.isEmpty {
                Section("Historical X01 Observation Lineage") {
                    ForEach(observations) { observation in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(observation.rawAssetID.uuidString)
                                .font(.caption.monospaced())
                            Text(observation.observedFacts.joined(separator: " · "))
                            Text("\(observation.evidenceFrameIDs.count) Evidence refs · confidence \(observation.confidence.formatted(.number.precision(.fractionLength(2))))")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                }
            }

            if let observations = result.stagedObservations, !observations.isEmpty {
                Section("X02 Observation Lineage") {
                    ForEach(observations) { observation in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(observation.rawAssetID.uuidString)
                                .font(.caption.monospaced())
                            Text("\(observation.status.rawValue) · \(observation.episodeCode) · quality \(observation.qualityScore.formatted(.number.precision(.fractionLength(2))))")
                            ForEach(observation.facts) { fact in
                                Text("\(fact.supportGrade.rawValue): \(fact.text)")
                            }
                            Text("\(observation.evidenceFrameIDs.count) presented Evidence refs")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                }
            }

            Section {
                Label("Internal research inspection only — this view is not a consumer design reference.", systemImage: "wrench.and.screwdriver")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(result.day.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}
