import SwiftUI

private struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "New profile"
    var fields = [Field()]
    struct Field: Codable, Identifiable, Equatable {
        var id = UUID()
        var label = ""
        var value = ""
    }
}

struct ProfileEditor: View {
    private static let key = "macProfiles"
    @State private var profiles = UserDefaults.standard.data(forKey: key)
        .flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? [Profile()]
    let fill: (String) -> Void

    var body: some View {
        VStack(alignment: .leading) {
            Text("Fill the previous field or copy its value. Mac profiles are stored unencrypted. Leave out passwords and card numbers.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                ForEach($profiles) { $profile in
                    GroupBox {
                        HStack {
                            TextField("Profile", text: $profile.name)
                            Button("Delete Profile") {
                                let id = profile.id
                                profiles.removeAll { $0.id == id }
                            }
                        }
                        ForEach($profile.fields) { $field in
                            HStack {
                                TextField("Label", text: $field.label)
                                TextField("Value", text: $field.value)
                                Button("Fill") { fill(field.value) }.disabled(field.value.isEmpty)
                                Button("Remove") {
                                    let id = field.id
                                    profile.fields.removeAll { $0.id == id }
                                }
                            }
                        }
                        Button("Add Field") { profile.fields.append(Profile.Field()) }
                    }
                }
            }.frame(height: 260)
            Button("Add Profile") { profiles.append(Profile()) }
        }.padding().frame(width: 500)
            .onChange(of: profiles) { _, updated in
                if let data = try? JSONEncoder().encode(updated) { UserDefaults.standard.set(data, forKey: Self.key) }
            }
    }
}
