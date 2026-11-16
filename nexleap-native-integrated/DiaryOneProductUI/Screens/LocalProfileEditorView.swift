import PhotosUI
import SwiftUI

/// Nexleap-1029: Figma 2541:16309. Profile changes stay in a draft until Save.
struct LocalProfileEditorView: View {
    @Bindable var model: LocalProfileEditorModel
    @State private var selectedPhoto: PhotosPickerItem?
    @FocusState private var nameFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    private func copy(_ en: String, _ zh: String) -> String { locale.language.languageCode?.identifier == "zh" ? zh : en }
    let onSaved: (LocalProfileSnapshot) -> Void
    let onClose: () -> Void

    var body: some View {
        let avatarName = model.displayName
        let avatarData = model.avatarJPEG
        return VStack(spacing: 0) {
            HStack {
                Button {
                    nameFocused = false
                    model.requestDismissal()
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .regular))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).disabled(model.state == .saving)
                .accessibilityLabel(copy("Back", "返回")).accessibilityIdentifier("profile.back")
                Text(copy("Edit Profile", "编辑资料")).font(.d1Settings.weight(.medium))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .accessibilityIdentifier("profile.title")
                Spacer()
            }.padding(.horizontal, D1Spacing.small).frame(height: 52)

            ScrollView {
                VStack(alignment: .leading, spacing: D1Spacing.section) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current) {
                        LocalProfileAvatarView(displayName: avatarName, jpegData: avatarData, size: 88)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.state == .saving || model.state == .confirmDiscard)
                    .accessibilityLabel(copy("Choose profile photo", "选择头像")).accessibilityIdentifier("profile.avatar.choose")
                    VStack(spacing: 0) {
                        PhotosPicker(selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current) {
                            photoAction(copy("Change photo", "更换头像"))
                        }
                        .buttonStyle(.plain).disabled(model.state == .saving || model.state == .confirmDiscard)
                        .accessibilityIdentifier("profile.avatar.change")
                        Button { selectedPhoto = nil; model.removeAvatar() } label: {
                            photoAction(copy("Remove photo", "移除头像"))
                        }
                        .buttonStyle(.plain).disabled(model.avatarJPEG == nil || model.state == .saving || model.state == .confirmDiscard)
                        .accessibilityIdentifier("profile.avatar.remove")
                    }
                    if model.state == .preparingAvatar {
                        Text(copy("Preparing photo…", "正在准备照片…")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("profile.avatar.preparing")
                    } else if model.avatarFailed {
                        Text(copy("Couldn’t use this photo. Choose another photo to try again.", "无法使用这张照片，请选择其他照片重试。"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("profile.avatar.failed")
                    }
                    Text(copy("Display Name", "显示名称")).font(.d1CaptionEmphasis).foregroundStyle(Color.d1TextSecondary)
                    TextField(copy("Display Name", "显示名称"), text: $model.displayName)
                        .font(.d1Body).textContentType(.nickname).autocorrectionDisabled()
                        .focused($nameFocused).submitLabel(.done).onSubmit { nameFocused = false }
                        .padding(.horizontal, 14).padding(.vertical, 14).frame(minHeight: 52)
                        .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.media))
                        .disabled(model.state == .saving)
                        .accessibilityIdentifier("profile.name")
                    Text(copy("My profile stays on this phone. Changes apply only after Save.", "我的资料仅保存在本机，点击保存后才会生效。"))
                        .font(.d1Description).foregroundStyle(Color.d1TextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(model.state == .saving ? copy("Saving…", "正在保存…") : model.state == .saveFailed ? copy("Try Again", "重试") : copy("Save", "保存")) {
                        nameFocused = false
                        Task { await model.save() }
                    }
                    .buttonStyle(LocalProfileSaveStyle()).disabled(!model.canSave)
                    .accessibilityIdentifier("profile.save")
                    if model.state == .saveFailed {
                        Text(copy("Couldn’t save. Your changes are still here.", "保存失败，修改仍保留在这里。"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("profile.save.failed")
                        if model.failureIsConflict {
                            Text(copy("A newer profile is already saved. Go back and reopen Edit Profile before changing it.", "已有更新的资料保存，请返回并重新打开编辑资料后再修改。"))
                                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                        }
                    }
                    if model.displayName.utf8.count > LocalProfileRules.maximumNameUTF8Bytes {
                        Text(copy("This name is too long to save. Please use a shorter name.", "名称太长，请使用短一些的名称。"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    }
                }
                .padding(.horizontal, D1Spacing.screen).padding(.top, D1Spacing.screen)
                .padding(.bottom, D1Spacing.large).frame(maxWidth: .infinity, alignment: .leading)
            }.scrollDismissesKeyboard(.interactively)
        }
        .d1ScreenBackground().toolbar(.hidden, for: .navigationBar, .tabBar)
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled(model.isDirty || model.isBusy)
        .background(SheetDismissAttemptObserver(blocked: model.isDirty || model.isBusy, onAttempt: model.requestDismissal))
        .sheet(isPresented: Binding(get: { model.state == .confirmDiscard }, set: { if !$0 { model.keepEditing() } })) {
            discardConfirmation
        }
        .task(id: selectedPhoto) {
            guard let item = selectedPhoto else { return }
            await model.prepareAvatar {
                try await item.loadTransferable(type: LocalProfilePickedAvatar.self)?.jpegData
            }
            if selectedPhoto == item { selectedPhoto = nil }
        }
        .onChange(of: model.shouldDismiss) { _, close in
            guard close else { return }
            if let saved = model.savedSnapshot { onSaved(saved) }
            onClose()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.editor")
    }

    private func photoAction(_ title: String) -> some View {
        HStack {
            Text(title).font(.d1Body)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14)).foregroundStyle(Color.d1TextSecondary)
        }
        .frame(minHeight: 60).contentShape(Rectangle())
    }

    private var discardConfirmation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(copy("Discard your changes?", "放弃未保存的修改？")).font(.d1SectionTitle)
                Text(copy("Your unsaved profile changes will be lost.", "未保存的资料修改将会丢失。"))
                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { discardButtons }
                    VStack(alignment: .leading, spacing: 10) { discardButtons }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, D1Spacing.screen).padding(.top, 18)
        .foregroundStyle(Color.d1TextPrimary)
        .presentationBackground(Color.d1BackgroundBase)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(260)])
        .presentationCornerRadius(D1Radius.sheet).presentationDragIndicator(.hidden)
        .accessibilityIdentifier("profile.discard.confirmation")
    }

    @ViewBuilder private var discardButtons: some View {
        Button(copy("Keep Editing", "继续编辑")) { model.keepEditing() }
            .buttonStyle(D1NoteActionStyle(minimumWidth: 145)).accessibilityIdentifier("profile.keep")
        Button(copy("Discard", "放弃修改")) { model.discard() }
            .buttonStyle(D1NoteActionStyle(primary: true, minimumWidth: 145))
            .accessibilityIdentifier("profile.discard")
    }
}

private struct LocalProfileSaveStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.d1Action).padding(.horizontal, 14).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(enabled ? Color.d1BackgroundElevated : Color.d1TextTertiary)
            .background(enabled ? Color.d1TextPrimary : Color.d1BackgroundSubtle,
                        in: RoundedRectangle(cornerRadius: D1Radius.media))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}
