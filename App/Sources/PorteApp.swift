import AppKit
import AVFoundation
import SwiftUI

struct PorteApp: App {
    @StateObject private var moteur = Moteur()

    var body: some Scene {
        MenuBarExtra {
            VueMenu(m: moteur)
        } label: {
            Image(nsImage: Icones.barre())
        }
        .menuBarExtraStyle(.window)
    }
}

@main
enum Lancement {
    static func main() {
        // `--capture fichier.png` : dessine le menu dans une image puis quitte (pour vérifier le rendu).
        // `--generer-icone dossier.iconset` : dessine l'icône de l'app à toutes les tailles (utilisé par construire-app.sh).
        if let i = CommandLine.arguments.firstIndex(of: "--generer-icone"), i + 1 < CommandLine.arguments.count {
            do { try Icones.genererIconset(URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0) }
            catch { print("icône :", error.localizedDescription); exit(1) }
        }
        #if OUTILS  // outils de test : seulement avec « OUTILS=1 ./construire-app.sh »
        // `--sons` : liste les sons trouvés dans l'app (nom, groupe, durée) puis quitte.
        if CommandLine.arguments.contains("--sons") {
            for humeur in ["triste", "heureux"] {
                print("[\(humeur)]")
                for s in Son.charger(humeur) {
                    let f = try? AVAudioFile(forReading: s.url)
                    let duree = f.map { Double($0.length) / $0.fileFormat.sampleRate } ?? -1
                    print(String(format: "  %-30@ %.2f s", s.nom as NSString, duree))
                }
            }
            exit(0)
        }
        // `--test-import source.mp3 destination.wav` : prépare un son comme le bouton « Importer », puis quitte.
        if let i = CommandLine.arguments.firstIndex(of: "--test-import"), i + 2 < CommandLine.arguments.count {
            do {
                try Importeur.preparer(URL(fileURLWithPath: CommandLine.arguments[i + 1]),
                                       vers: URL(fileURLWithPath: CommandLine.arguments[i + 2]))
                print("importé")
                exit(0)
            } catch {
                print("erreur :", error.localizedDescription)
                exit(1)
            }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--capture"), i + 1 < CommandLine.arguments.count {
            capturer(vers: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            return
        }
        #endif
        PorteApp.main()
    }

    #if OUTILS
    @MainActor
    static func capturer(vers url: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let env = ProcessInfo.processInfo.environment
        let vue: NSView
        var taille: NSSize
        switch env["CAPTURE_VUE"] {
        case "fond":
            // Un bureau 1440×900 avec un Dock de 70 px. ETAT, YEUX, COULEUR, FERMETURE au choix.
            let fond = Fond(apercu: true)
            if let c = env["COULEUR"] { fond.couleurHex = c }
            var v = Visage()
            v.etat = ["cligne": .cligne, "dort": .dort, "heureuse": .heureuse, "soupire": .soupire,
                      "siffle": .siffle][env["ETAT"] ?? ""] ?? .normal
            v.bouche = ["sourire": .sourire, "moue": .moue][env["BOUCHE"] ?? ""] ?? .trait
            v.fermeture = Double(env["FERMETURE"] ?? "0") ?? 0
            v.regard = CGPoint(x: Double(env["REGARD_X"] ?? "0") ?? 0, y: Double(env["REGARD_Y"] ?? "0") ?? 0)  // -1 à 1
            v.phase = 0.6
            v.couleurFond = fond.couleur
            if let e = env["ENCRE"] { v.couleurEncre = Color(hex: e) }
            v.avecBouche = env["SANS_BOUCHE"] == nil
            v.avecSourcils = env["SANS_SOURCILS"] == nil
            fond.visage = v
            taille = NSSize(width: 1440, height: 900)
            vue = NSHostingView(rootView: VueFond(fond: fond).frame(width: 1440, height: 900))
        default:
            let moteur = Moteur()
            let sombre = env["APPARENCE"] == "sombre"
            vue = NSHostingView(rootView: VueMenu(m: moteur).background(Color(white: sombre ? 0.22 : 0.965)))
            taille = vue.fittingSize
        }
        vue.appearance = NSAppearance(named: env["APPARENCE"] == "sombre" ? .darkAqua : .aqua)
        let fenetre = NSWindow(contentRect: NSRect(origin: .zero, size: taille), styleMask: .borderless,
                               backing: .buffered, defer: false)
        fenetre.contentView = vue
        vue.frame = NSRect(origin: .zero, size: taille)
        vue.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = vue.bitmapImageRepForCachingDisplay(in: vue.bounds) else { exit(1) }
        vue.cacheDisplay(in: vue.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("capture :", url.path, Int(taille.width), "×", Int(taille.height))
        exit(0)
    }
    #endif
}
