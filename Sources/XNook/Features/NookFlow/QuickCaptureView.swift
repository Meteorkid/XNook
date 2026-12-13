import SwiftUI

struct QuickCaptureView: View {
    @Bindable var capture: QuickCapture
    let inbox: PendingTaskCoordinator
    let resources: FocusResourceCoordinator
    @FocusState private var inputFocused: Bool

    private var taskChanged: Bool {
        capture.kind == .link && capture.linkTaskID != nil && capture.linkTaskID != resources.manager.activeSession?.id
    }
    private var canSubmit: Bool {
        !capture.isSaving && !taskChanged && !(capture.kind == .task && (inbox.isBusy || inbox.pending.storageError != nil))
            && !capture.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.quickCapture).font(.headline)
                Spacer()
                Button(L10n.flowClose) { capture.isPresented = false }
                    .controlSize(.small).keyboardShortcut(.cancelAction)
            }
            Picker(L10n.quickCapture, selection: $capture.kind) {
                ForEach(QuickCapture.Kind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .labelsHidden().pickerStyle(.segmented)
            .disabled(capture.isSaving)
            .expandedPanelDebugFrame(id: "captureKinds")
            Group {
                switch capture.kind {
                case .task:
                    TextField(L10n.inboxPlaceholder, text: $capture.text)
                case .note:
                    TextField(L10n.localized(zh: "写下笔记，首行用作标题", en: "First line becomes the note title"),
                              text: $capture.text, axis: .vertical)
                        .lineLimit(2...6)
                case .link:
                    TextField(L10n.flowWebAddress, text: $capture.text)
                        .accessibilityLabel(L10n.flowWebAddressLabel)
                }
            }
            .textFieldStyle(.roundedBorder)
            .focused($inputFocused)
            .onSubmit(submit)
            .expandedPanelDebugFrame(id: "captureInput")
            if capture.kind == .link {
                TextField(L10n.flowWebTitle, text: $capture.linkTitle)
                    .textFieldStyle(.roundedBorder).onSubmit(submit)
                linkDestination
            }
            HStack {
                if let message = taskChanged ? L10n.captureTaskChanged : capture.error {
                    Text(message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else if let message = capture.savedMessage {
                    Label(message, systemImage: "checkmark").foregroundStyle(.secondary)
                } else if capture.kind == .task {
                    Text(L10n.inboxTitle).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if capture.kind == .task && inbox.needsRecovery {
                    Button(L10n.inboxRecovery) { Task { await inbox.retryStorage() } }
                        .disabled(inbox.isBusy)
                }
                Button(L10n.localized(zh: "保存", en: "Save"), action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmit)
                    .fixedSize()
                    .accessibilityIdentifier("captureSave")
                    .expandedPanelDebugFrame(id: "captureSave")
            }
            .font(.caption)
        }
        .padding(16)
        .frame(width: 340)
        .expandedPanelDebugFrame(id: "captureRoot")
        .onChange(of: inbox.pending.storageError, initial: true) { _, _ in
            capture.reconcileTask(in: inbox)
        }
        .task(id: capture.kind) {
            inputFocused = true
            if capture.kind == .task { await inbox.prepare() }
        }
    }

    private var linkDestination: some View {
        Picker(L10n.localized(zh: "保存至", en: "Save to"), selection: $capture.linkTaskID) {
            Text(QuickCapture.Kind.note.title).tag(nil as UUID?)
            if let task = resources.manager.activeSession {
                Text(L10n.localized(zh: "当前任务", en: "Current task") + " · " + task.title)
                    .lineLimit(1).tag(Optional(task.id))
            }
            if taskChanged {
                Text(L10n.localized(zh: "请重新选择", en: "Choose again")).tag(capture.linkTaskID)
            }
        }
        .pickerStyle(.menu).lineLimit(1)
        .expandedPanelDebugFrame(id: "captureDestination")
    }

    private func submit() {
        guard canSubmit else { return }
        let composing = (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true
        Task {
            if await capture.submit(inbox: inbox, resources: resources, hasMarkedText: composing) {
                inputFocused = true
            }
        }
    }
}
