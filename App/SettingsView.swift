import AppKit
import EventKit
import SafariServices
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let reminders: ReminderService

    @State private var extensionEnabled: Bool?
    @State private var remindersStatus = EKEventStore.authorizationStatus(for: .reminder)
    @State private var classRoot = Settings.classRoot
    @State private var fileExtension = ""
    @State private var defaultAppMessage = ""

    var body: some View {
        Form {
            Section("Global quick actions") {
                Text("Right-click to show The Small Things beside an app’s menu. Shift + right-click skips the panel. Choose Allow Access to Clicked Items in the grid menu to recognize files, images, and selected text. Control + S shows all tools.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section("Set up Safari") {
                LabeledContent("Extension") {
                    Text(extensionStatusText).foregroundStyle(.secondary)
                }
                Text("Safari only loads this extension after you turn on Develop > Developer Settings > Allow Unsigned Extensions. Safari turns that off whenever it quits, because this build isn't signed with a developer certificate.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Open Safari Extension Settings") {
                    SFSafariApplication.showPreferencesForExtension(withIdentifier: ExtensionInfo.identifier) { _ in
                        DispatchQueue.main.async { refreshExtension() }
                    }
                }
            }

            Section("Reminders") {
                LabeledContent("Access") {
                    Text(remindersStatusText).foregroundStyle(.secondary)
                }
                if remindersStatus != .fullAccess {
                    Button("Allow Reminders") {
                        Task { @MainActor in
                            _ = try? await reminders.requestAccess()
                            remindersStatus = reminders.status
                        }
                    }
                }
            }

            Section("Class folders") {
                LabeledContent("Main folder") {
                    Text(classRoot?.path ?? "Not chosen")
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Text("Files named for a class go into a subfolder with that class's name, which is created if needed.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Choose Folder…", action: chooseClassRoot)
            }

            Section("Default apps") {
                TextField("File type", text: $fileExtension, prompt: Text("pdf"))
                Text("Choose which app opens every file of this type.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Choose App…", action: chooseDefaultApp)
                    .disabled(fileType == nil)
                if !defaultAppMessage.isEmpty {
                    Text(defaultAppMessage).font(.callout)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 560)
        .onAppear {
            refreshExtension()
            remindersStatus = reminders.status
        }
    }

    private var fileType: UTType? {
        let trimmed = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        return trimmed.isEmpty ? nil : UTType(filenameExtension: trimmed)
    }

    private var extensionStatusText: String {
        switch extensionEnabled {
        case .some(true): return "On"
        case .some(false): return "Off"
        case .none: return "Not found by Safari yet"
        }
    }

    private var remindersStatusText: String {
        switch remindersStatus {
        case .fullAccess: return "Allowed"
        case .denied, .restricted: return "Blocked. Change it in System Settings > Privacy & Security > Reminders."
        default: return "Not set"
        }
    }

    private func refreshExtension() {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: ExtensionInfo.identifier) { state, _ in
            DispatchQueue.main.async { extensionEnabled = state?.isEnabled }
        }
    }

    private func chooseClassRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        if panel.runModal() == .OK, let url = panel.url {
            Settings.classRoot = url
            classRoot = url
        }
    }

    private func chooseDefaultApp() {
        guard let type = fileType else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Use App"
        guard panel.runModal() == .OK, let app = panel.url else { return }
        let name = app.deletingPathExtension().lastPathComponent
        let label = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) { error in
            DispatchQueue.main.async {
                defaultAppMessage = error == nil
                    ? ".\(label) files now open in \(name)."
                    : "Couldn't change it: \(error!.localizedDescription)"
            }
        }
    }
}
