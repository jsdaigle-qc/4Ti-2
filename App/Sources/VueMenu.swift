import SwiftUI


/// Le menu qui s'ouvre sous l'icône de la barre du haut (voir la maquette Figma).
struct VueMenu: View {
    @ObservedObject var m: Moteur

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            entete
            Separateur()

            TitreSection("Sighs")
            ChoixSon(moment: "When closing", sons: m.choixFermeture, selection: $m.sonFermeture, m: m,
                     importer: { m.importer(pourOuverture: false) })
            ChoixSon(moment: "When opening", sons: m.choixOuverture, selection: $m.sonOuverture, m: m,
                     importer: { m.importer(pourOuverture: true) })

            Separateur()
            TitreSection("When the screen goes down")
            LigneReglage(icone: "speaker.wave.2", titre: "Lower the sound", sousTitre: "All of the Mac's sound",
                         valeur: $m.baisserSon)
            if m.luminositeDisponible {
                LigneReglage(icone: "sun.max", titre: "Lower the brightness", sousTitre: "Mac screen",
                             valeur: $m.baisserLuminosite)
            }
            sensibilite

            Separateur()
            SectionFond(fond: m.fond)

            Separateur()
            LigneReglage(icone: "power", titre: "Open at login", sousTitre: nil,
                         valeur: Binding(get: { m.lanceAuDemarrage }, set: { m.lanceAuDemarrage = $0 }))
            Separateur()
            BoutonMenu("About 4Ti-2") { m.aPropos() }
            BoutonMenu("Quit", raccourci: "⌘Q") { m.quitter() }
                .keyboardShortcut("q")

            if let avert = m.avertissement {
                Text(avert)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 6)
            }
            Text("“Leaving already? …Oh, you’re back!”")
                .font(.system(size: 11).italic())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 6).padding(.bottom, 4)
        }
        .padding(6)
        .frame(width: 300)
    }

    private var entete: some View {
        HStack(spacing: 10) {
            LogoOeil()
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "4Ti-2").font(.system(size: 13, weight: .semibold))
                Group {
                    if !m.capteurDisponible {
                        Text("No lid angle sensor on this Mac.")
                    } else if m.actif {
                        Text("Screen at \(m.angleAffiche)° · ready to sigh")
                    } else {
                        Text("Paused. Finally some rest.")
                    }
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Toggle("On", isOn: $m.actif)
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .disabled(!m.capteurDisponible)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    private var sensibilite: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Sigh when the screen goes below").font(.system(size: 13))
                Spacer()
                Text("\(Int(m.angleSoupir))°").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            // À gauche « tôt » = grand angle ; à droite « tard » = petit angle.
            Slider(value: Binding(get: { 140 - m.angleSoupir }, set: { m.angleSoupir = (140 - $0).rounded() }),
                   in: 40...100)
                .controlSize(.small)
            HStack {
                Text("Early"); Spacer(); Text("Late")
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

/// Le fond d'écran vivant, directement dans le menu : interrupteur + accès aux réglages détaillés.
struct SectionFond: View {
    @ObservedObject var fond: Fond

    var body: some View {
        TitreSection("Live wallpaper")
        LigneReglage(icone: "eyes", titre: "Eyes on the desktop", sousTitre: nil, valeur: $fond.actif)
        if fond.actif {
            // Couleur du fond : 6 claires, 3 foncées renversées, le vert rétro, et n'importe laquelle
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 8), count: 6), alignment: .leading, spacing: 6) {
                ForEach(Fond.couleurs.indices, id: \.self) { i in
                    let c = Fond.couleurs[i]
                    Button { fond.choisir(c) } label: {
                        Pastille(fond: Color(hex: c.fond), encre: c.encre.isEmpty ? nil : Color(hex: c.encre),
                                 choisie: fond.estChoisie(c))
                    }
                    .buttonStyle(.plain)
                    .help(Text(c.nom))
                }
                Button { fond.ouvrirSelecteurCouleurs() } label: {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                        .overlay(Image(systemName: "eyedropper").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .shadow(radius: 1))
                        .frame(width: 22, height: 22)
                        .padding(2)
                        .overlay(Circle().stroke(fond.couleurPerso ? Color.primary : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .help(Text("Any color…"))
            }
            .padding(.horizontal, 10).padding(.vertical, 4)

            // Écran où vivent les yeux
            HStack {
                Text("Screen").font(.system(size: 13))
                Spacer(minLength: 8)
                Picker("Screen", selection: Binding(get: { fond.ecranAffiche }, set: { fond.ecranID = $0 })) {
                    ForEach(fond.ecrans, id: \.id) { Text($0.nom).tag($0.id) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize().controlSize(.small)
            }
            .padding(.horizontal, 10).padding(.vertical, 2)

            // Comportement : cases à cocher compactes sur deux colonnes
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow { Case("Blinks", $fond.cligne); Case("Follows the mouse", $fond.suitSouris) }
                GridRow { Case("Closes its eyes", $fond.fermeYeux); Case("Falls asleep", $fond.sendort) }
                GridRow { Case("Whistles", $fond.siffle); Case("Mouth", $fond.bouche) }
                GridRow { Case("Eyebrows", $fond.sourcils); Color.clear.frame(height: 1) }
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 2)
        }
    }
}

/// Une pastille de couleur avec un petit « pixel » de la couleur des yeux (noir, blanc ou vert).
private struct Pastille: View {
    let fond: Color
    let encre: Color?
    let choisie: Bool
    var body: some View {
        Circle().fill(fond)
            .overlay(Circle().stroke(Color.primary.opacity(0.15)))
            .overlay(RoundedRectangle(cornerRadius: 1.5).fill(encre ?? (fond.estSombre ? .white : Color(white: 0.067)))
                .frame(width: 7, height: 7))
            .frame(width: 22, height: 22)
            .padding(2)
            .overlay(Circle().stroke(choisie ? Color.primary : .clear, lineWidth: 2))
    }
}

private struct Case: View {
    let texte: LocalizedStringKey
    @Binding var valeur: Bool
    init(_ texte: LocalizedStringKey, _ valeur: Binding<Bool>) { self.texte = texte; _valeur = valeur }
    var body: some View {
        Toggle(isOn: $valeur) { Text(texte).font(.system(size: 12)) }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Petites pièces

struct Separateur: View {
    var body: some View { Divider().padding(.horizontal, 10).padding(.vertical, 5) }
}

struct TitreSection: View {
    let texte: LocalizedStringKey
    init(_ texte: LocalizedStringKey) { self.texte = texte }
    var body: some View {
        Text(texte).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.top, 2).padding(.bottom, 6)
    }
}

struct ChoixSon: View {
    let moment: LocalizedStringKey
    let sons: [Son]
    @Binding var selection: String
    let m: Moteur
    let importer: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(moment).font(.system(size: 13)).fixedSize()
            Spacer(minLength: 0)
            Picker(moment, selection: $selection) {
                ForEach(sons) { Text($0.nom).tag($0.id) }
            }
            .pickerStyle(.menu).labelsHidden().controlSize(.small).frame(maxWidth: 165)
            Button(action: importer) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help(Text("Import a sound…"))
            Button { m.ecouter(selection) } label: {
                Image(systemName: "play.fill").font(.system(size: 8))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help(Text("Listen"))
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 4)
    }
}

struct LigneReglage: View {
    let icone: String
    let titre: LocalizedStringKey
    let sousTitre: LocalizedStringKey?
    @Binding var valeur: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icone)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 1) {
                Text(titre).font(.system(size: 13))
                if let sousTitre { Text(sousTitre).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Toggle(titre, isOn: $valeur).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
    }
}

/// État de survol (pas de @State : sans Xcode complet, sa macro n'est pas disponible).
final class Survol: ObservableObject { @Published var actif = false }

/// Élément de menu avec surbrillance au survol, comme un vrai menu macOS.
struct BoutonMenu: View {
    let titre: LocalizedStringKey
    var raccourci: String? = nil
    let action: () -> Void
    @StateObject private var etat = Survol()
    private var survol: Bool { etat.actif }

    init(_ titre: LocalizedStringKey, raccourci: String? = nil, action: @escaping () -> Void) {
        self.titre = titre; self.raccourci = raccourci; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(titre)
                Spacer()
                if let raccourci { Text(raccourci).foregroundStyle(survol ? .white.opacity(0.8) : .secondary) }
            }
            .font(.system(size: 13))
            .foregroundStyle(survol ? .white : .primary)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(survol ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { etat.actif = $0 }
    }
}
