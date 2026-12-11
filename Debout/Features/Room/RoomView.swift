import SwiftUI
import DeboutCore

/// Chambre 3D personnelle + personnalisation du personnage et de la déco.
struct RoomView: View {
    @Environment(AppModel.self) private var model
    @State private var customizing = false
    @State private var previewState: CharacterState = .idle

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                RoomSceneView(room: model.store.room,
                              players: [ScenePlayer(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "Moi",
                                                    avatar: model.store.avatar, state: previewState)])
                    .ignoresSafeArea(edges: .top)
                VStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            stateButton("Dormir", .sleeping, "moon.zzz.fill")
                            stateButton("Debout", .idle, "figure.stand")
                            stateButton("Squats", .exercising(.squats), "figure.cross.training")
                            stateButton("Pompes", .exercising(.pushups), "figure.strengthtraining.traditional")
                            stateButton("Marche", .exercising(.steps), "figure.walk")
                            stateButton("Victoire", .celebrating, "trophy.fill")
                        }
                        .padding(.horizontal, 20)
                    }
                    Button { customizing = true } label: { Label("Personnaliser", systemImage: "paintbrush.fill") }
                        .buttonStyle(.chunky)
                        .padding(.horizontal, 20)
                }
                .padding(.bottom, 16)
            }
            .navigationTitle("Ma chambre")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $customizing) {
                CustomizationView().presentationDetents([.medium, .large])
            }
        }
    }

    private func stateButton(_ title: String, _ state: CharacterState, _ symbol: String) -> some View {
        Button { previewState = state } label: {
            Label(title, systemImage: symbol)
                .font(Theme.rounded(13, .bold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(previewState == state ? AnyShapeStyle(Theme.sunriseGradient) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                .foregroundStyle(previewState == state ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct CustomizationView: View {
    @Environment(AppModel.self) private var model
    enum Part: String, CaseIterable { case character = "Personnage", room = "Chambre" }
    @State private var part: Part = .character

    var body: some View {
        @Bindable var store = model.store
        let level = model.level.number
        NavigationStack {
            Form {
                Picker("", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                if part == .character {
                    Section("Peau") { ColorSwatchPicker(colors: AvatarConfig.skinPalette, selection: $store.avatar.skin) }
                    Section("Cheveux") {
                        ColorSwatchPicker(colors: AvatarConfig.hairPalette, selection: $store.avatar.hair)
                        Picker("Coiffure", selection: $store.avatar.hairStyle) {
                            ForEach(HairStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("Haut") { ColorSwatchPicker(colors: AvatarConfig.outfitPalette, selection: $store.avatar.outfit) }
                    Section("Bas") { ColorSwatchPicker(colors: AvatarConfig.pantsPalette, selection: $store.avatar.pants) }
                    Section("Accessoire") {
                        ForEach(Accessory.allCases) { acc in
                            unlockRow(title: acc.title, required: acc.requiredLevel, level: level,
                                      selected: store.avatar.accessory == acc) { store.avatar.accessory = acc }
                        }
                    }
                } else {
                    Section("Murs") { ColorSwatchPicker(colors: RoomConfig.wallPalette, selection: $store.room.wall) }
                    Section("Sol") { ColorSwatchPicker(colors: RoomConfig.floorPalette, selection: $store.room.floor) }
                    Section("Couette") { ColorSwatchPicker(colors: RoomConfig.blanketPalette, selection: $store.room.blanket) }
                    Section("Décoration") {
                        ForEach(Decoration.allCases) { deco in
                            unlockRow(title: deco.title, required: deco.requiredLevel, level: level,
                                      selected: store.room.decorations.contains(deco)) {
                                if store.room.decorations.contains(deco) { store.room.decorations.remove(deco) }
                                else { store.room.decorations.insert(deco) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Personnaliser")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear {
                Task { try? await model.backend.updateProfile(avatar: model.store.avatar, room: model.store.room) }
            }
        }
    }

    private func unlockRow(title: String, required: Int, level: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        let unlocked = level >= required
        return Button(action: { if unlocked { Haptics.tap(); action() } }) {
            HStack {
                Text(title)
                Spacer()
                if !unlocked {
                    Label("Niv. \(required)", systemImage: "lock.fill").font(Theme.rounded(12, .bold)).foregroundStyle(.secondary)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.sunrise)
                }
            }
        }
        .foregroundStyle(unlocked ? .primary : .secondary)
    }
}
