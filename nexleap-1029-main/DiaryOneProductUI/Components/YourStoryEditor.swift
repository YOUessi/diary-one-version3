import SwiftUI
import UIKit

struct YourStoryEditor: View {
    @Bindable var model: UserStoryEditorModel
    let onSaved: (UserStorySnapshot) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var inputFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.hasConfirmation {
                    confirmation
                } else {
                    RoundedRectangle(cornerRadius: 2).fill(Color.d1BorderSubtle).frame(width: 36, height: 4)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(model.original.text == nil ? "Add my story" : "Edit my story"))
                        .font(.d1ChapterTitle).fixedSize(horizontal: false, vertical: true)
                    Text("What would you like to remember about this memory?")
                        .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    input
                    actions
                    Text("This is saved separately from the AI summary.")
                        .font(.d1Caption).foregroundStyle(Color.d1TextTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.state == .saving {
                        Text("Saving…").font(.d1BodyEmphasis).foregroundStyle(Color.d1TextSecondary)
                    } else if model.state == .saveFailed {
                        Text("Couldn’t save. Your text is still here.")
                            .font(.d1CaptionEmphasis).foregroundStyle(Color.d1TextSecondary)
                        if model.failureIsConflict { conflictHelp }
                    } else if model.original.text != nil {
                        Button("Remove note") { inputFocused = false; model.requestRemoval() }
                            .buttonStyle(D1NoteActionStyle()).frame(minWidth: 128, minHeight: 44)
                            .accessibilityIdentifier("note.remove")
                    }
                }
            }
            .padding(.horizontal, D1Spacing.screen).padding(.top, 12).padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.d1BackgroundElevated)
        .foregroundStyle(Color.d1TextPrimary)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(466), .large])
        .presentationCornerRadius(D1Radius.sheet)
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(model.preventsDismissal)
        .background(SheetDismissAttemptObserver(
            blocked: model.preventsDismissal,
            onAttempt: { inputFocused = false; model.requestDismissal() }
        ))
        .onChange(of: model.shouldDismiss) { _, close in
            guard close else { return }
            if let snapshot = model.savedSnapshot { onSaved(snapshot) }
            dismiss()
        }
        .onDisappear { model.deactivate() }
        .accessibilityIdentifier("note.editor")
    }

    private var input: some View {
        ZStack(alignment: .topLeading) {
            if model.text.isEmpty {
                Text("Add a person, detail, or why this memory mattered to you.")
                    .font(.d1Body).foregroundStyle(Color.d1TextTertiary)
                    .padding(.horizontal, 13).padding(.top, 11)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            TextEditor(text: $model.text).font(.d1Body).lineSpacing(3)
                .scrollContentBackground(.hidden).padding(.horizontal, 8).padding(.vertical, 3)
                .focused($inputFocused).disabled(model.isBusy)
                .accessibilityLabel("My story").accessibilityIdentifier("note.input")
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 210 : 132)
        .background(Color.d1BackgroundBase)
        .clipShape(RoundedRectangle(cornerRadius: D1Radius.media))
        .overlay(RoundedRectangle(cornerRadius: D1Radius.media).stroke(Color.d1BorderSubtle, lineWidth: 1))
    }
    private var actions: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            if model.state == .saveFailed {
                saveButton("Try Again", width: 104)
                cancelButton
            } else if !model.isBusy {
                cancelButton
                saveButton("Save", width: 88)
            }
        }.frame(minHeight: 48)
    }
    private var cancelButton: some View {
        Button("Cancel") { inputFocused = false; model.requestDismissal() }
            .buttonStyle(D1NoteActionStyle()).frame(minWidth: 88, minHeight: 44)
            .accessibilityIdentifier("note.cancel")
    }
    private func saveButton(_ title: String, width: CGFloat) -> some View {
        Button(title) { inputFocused = false; Task { await model.save() } }
            .buttonStyle(D1NoteActionStyle(primary: true, minimumWidth: width)).frame(minWidth: width, minHeight: 44)
            .disabled(!model.canSave).accessibilityIdentifier("note.save")
    }
    private var conflictHelp: some View {
        Text("A newer note is already saved. Reopen it before making another change; this text has not replaced it.")
            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
    }
    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(LocalizedStringKey(confirmationTitle)).font(.d1ChapterTitle)
            Text(LocalizedStringKey(confirmationMessage)).font(.d1Body).lineSpacing(3).foregroundStyle(Color.d1TextSecondary)
            if model.state == .removing {
                Text("Please wait…").font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { confirmationButtons }
                    VStack(alignment: .leading, spacing: 10) { confirmationButtons }
                }
                if model.failureIsConflict { conflictHelp }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.d1BackgroundBase, in: RoundedRectangle(cornerRadius: D1Radius.media))
        .accessibilityElement(children: .contain)
    }
    @ViewBuilder private var confirmationButtons: some View {
        let discarding = model.state == .confirmDiscard
        Button(LocalizedStringKey(discarding ? "Keep Editing" : "Keep note")) { model.keepEditing() }
            .buttonStyle(D1NoteActionStyle(minimumWidth: 145)).frame(minWidth: 145, minHeight: 44)
            .accessibilityIdentifier("note.keep")
        Button(LocalizedStringKey(discarding ? "Discard" : model.state == .removeFailed ? "Try Again" : "Remove note")) {
            if discarding { model.discard() } else { Task { await model.remove() } }
        }
        .buttonStyle(D1NoteActionStyle(primary: true, minimumWidth: 145)).frame(minWidth: 145, minHeight: 44)
        .accessibilityIdentifier("note.confirm")
    }
    private var confirmationTitle: String {
        switch model.state {
        case .confirmDiscard: "Discard your changes?"
        case .removing: "Removing note…"
        case .removeFailed: "Couldn’t remove note"
        default: "Remove your note?"
        }
    }
    private var confirmationMessage: String {
        switch model.state {
        case .confirmDiscard: "Your unsaved changes to this story will be lost."
        case .removing: "Please wait. The AI summary and media will not be changed."
        case .removeFailed: "Your saved note is unchanged. You can try again."
        default: "Only your note will be removed. The AI summary and media stay unchanged. Any unsaved edits will also be discarded."
        }
    }
}

struct D1NoteActionStyle: ButtonStyle {
    var primary = false
    var minimumWidth: CGFloat = 88
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.d1Action).multilineTextAlignment(.center)
            .padding(.horizontal, 12).frame(minWidth: minimumWidth, minHeight: 44)
            .foregroundStyle(primary ? (enabled ? Color.d1BackgroundElevated : Color.d1TextTertiary) : Color.d1TextSecondary)
            .background(primary ? (enabled ? Color.d1TextPrimary : Color.d1BackgroundSubtle) : Color.clear,
                        in: RoundedRectangle(cornerRadius: D1Radius.media))
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Rectangle())
    }
}

/// SwiftUI's disabled dismissal alone gives no "attempted" callback. Forward the native
/// sheet attempt into the same Cancel decision, preserving the existing system delegate.
struct SheetDismissAttemptObserver: UIViewControllerRepresentable {
    let blocked: Bool
    let onAttempt: () -> Void
    func makeUIViewController(context: Context) -> ObserverController { ObserverController() }
    func updateUIViewController(_ controller: ObserverController, context: Context) {
        controller.blocked = blocked
        controller.onAttempt = onAttempt
        controller.install()
        // SwiftUI may update its sheet delegate after this representable update.
        DispatchQueue.main.async { [weak controller] in controller?.install() }
    }
    final class ObserverController: UIViewController, UIAdaptivePresentationControllerDelegate {
        var blocked = false
        var onAttempt: (() -> Void)?
        private weak var priorDelegate: UIAdaptivePresentationControllerDelegate?
        private weak var observed: UIPresentationController?
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); install() }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); install() }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); install() }
        func install() {
            // Child controllers can expose a presentation controller without being
            // the presented sheet. Resolve only the modal that contains this view,
            // in this window, rather than replacing a child controller's delegate.
            guard let window = view.window else { return }
            var host = window.rootViewController
            while let presented = host?.presentedViewController { host = presented }
            guard let host, host.presentingViewController != nil,
                  view.isDescendant(of: host.view),
                  let presentation = host.presentationController else { return }
            if presentation.delegate !== self {
                priorDelegate = presentation.delegate
                observed = presentation
                presentation.delegate = self
            }
        }
        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            if blocked {
                DispatchQueue.main.async { [weak self] in self?.onAttempt?() }
                return false
            }
            return priorDelegate?.presentationControllerShouldDismiss?(presentationController) ?? true
        }
        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) { onAttempt?() }
        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            priorDelegate?.presentationControllerWillDismiss?(presentationController)
        }
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            priorDelegate?.presentationControllerDidDismiss?(presentationController)
        }
    }
}
