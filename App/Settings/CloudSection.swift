import SwiftUI
import ThresholdKit

/// The copy in iCloud: whether it is kept, when it was written, and the way back.
struct CloudSection: View {
    private enum Question: Identifiable { case replace, restore; var id: Self { self } }
    @State private var question: Question?
    @State private var hasFailed = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle(isOn: Binding { model.isCloudOn } set: { on in
                // A copy that this phone did not write may be all that is left of an older one.
                if on, model.cloudCopy != nil { question = .replace } else { model.setCloud(on) }
            }) { Label("Keep everything in iCloud", systemImage: "icloud") }
                .tint(Palette.control)
            if let copy = model.cloudCopy {
                LabeledContent("Last copy") { Text(copy.saved, format: .dateTime.day().month().hour().minute()).monospacedDigit().foregroundStyle(Palette.secondary) }
            }
            if model.isCloudElsewhere {
                Text("Another device writes this copy now, so this one no longer changes it.").font(.subheadline).foregroundStyle(Palette.secondary)
                Button("Write it from this device") { question = .replace }
            }
            if model.isCloudFull {
                Text("Your history is too large for iCloud. Export a backup instead.").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            if model.cloudCopy != nil, !model.isCloudOn || model.isCloudElsewhere {
                Button { question = .restore } label: { Label("Get the days of this copy back", systemImage: "icloud.and.arrow.down") }
            }
        } header: {
            Text("iCloud").foregroundStyle(Palette.secondary)
        } footer: {
            Text("Your days, places, corrections and limits are copied to your own iCloud account after each change, and a new iPhone can get them back. They are shared with nobody. Turning this off deletes the copy.").foregroundStyle(Palette.secondary)
        }
        .alert(question == .restore ? "Replace everything with the copy in iCloud?" : "Replace the copy in iCloud?", isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, presenting: question) { question in
            switch question {
            case .replace: Button("Replace the copy", role: .destructive) { model.setCloud(true) }
            case .restore: Button("Replace everything", role: .destructive) { Task { do { try await model.restoreFromCloud() } catch { hasFailed = true } } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { question in
            switch question {
            case .replace: Text("The days of this device take its place. You cannot undo this.")
            case .restore: Text("It replaces your limits, your corrections and every day found on this device. You cannot undo this.")
            }
        }
        .alert("The copy cannot be read", isPresented: $hasFailed) { Button("OK", role: .cancel) {} } message: { Text("Nothing was changed. Update the app if the copy comes from a newer version, then try again.") }
    }
}
