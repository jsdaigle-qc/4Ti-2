import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

func L(_ cle: String) -> String { Bundle.main.localizedString(forKey: cle, value: nil, table: nil) }

/// Un son jouable : un des deux sons livrés avec l'app, ou un son importé par la personne.
struct Son: Identifiable, Hashable {
    let id: String        // « triste/voix-soupir-cartoon », « heureux/… » ou « importe/<uuid> »
    let url: URL
    var nomPerso: String? = nil

    var nom: String {
        if let nomPerso { return nomPerso }
        if let n = Son.catalogue.first(where: { $0.id == id })?.nom { return L(n) }
        return id
    }

    /// Les sons livrés avec l'app (Freesound, CC0, voir sons/CREDITS.md).
    static let catalogue: [(id: String, nom: String)] = [
        ("triste/voix-soupir-cartoon", "Cartoon sigh"),
        ("heureux/voix-soupir-content", "Contented sigh"),
    ]
    static let fermerParDefaut = "triste/voix-soupir-cartoon"
    static let ouvrirParDefaut = "heureux/voix-soupir-content"

    static func charger(_ humeur: String) -> [Son] {
        guard let dossier = Bundle.main.resourceURL?.appendingPathComponent("sons/\(humeur)"),
              let fichiers = try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)
        else { return [] }
        return fichiers.filter { $0.pathExtension == "wav" }
            .map { Son(id: "\(humeur)/\($0.deletingPathExtension().lastPathComponent)", url: $0) }
            .sorted { $0.id < $1.id }
    }

    /// Où sont rangés les sons importés (repris de l'ancien dossier « Porte Soupirante » s'il existe).
    static let dossierImports: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let nouveau = support.appendingPathComponent("4Ti-2/Sons importés")
        let ancien = support.appendingPathComponent("Porte Soupirante/Sons importés")
        let fm = FileManager.default
        if !fm.fileExists(atPath: nouveau.path) && fm.fileExists(atPath: ancien.path) {
            try? fm.createDirectory(at: nouveau.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.moveItem(at: ancien, to: nouveau)
        }
        return nouveau
    }()
}

/// Tout ce que fait l'app : lire l'angle, soupirer (triste en fermant, ravie en ouvrant),
/// baisser le son et la luminosité, et animer les yeux du bureau.
@MainActor
final class Moteur: ObservableObject {
    private let prefs = UserDefaults.standard

    // MARK: Réglages (enregistrés)
    @Published var actif: Bool { didSet { prefs.set(actif, forKey: "actif"); actif ? demarrer() : arreter() } }
    @Published var sonFermeture: String { didSet { prefs.set(sonFermeture, forKey: "sonFermeture") } }
    @Published var sonOuverture: String { didSet { prefs.set(sonOuverture, forKey: "sonOuverture") } }
    @Published var baisserSon: Bool {
        didSet { prefs.set(baisserSon, forKey: "baisserSon"); if !baisserSon { volume.restaurer() } }
    }
    @Published var baisserLuminosite: Bool {
        didSet { prefs.set(baisserLuminosite, forKey: "baisserLuminosite"); if !baisserLuminosite { luminosite.restaurer() } }
    }
    @Published var angleSoupir: Double { didSet { prefs.set(angleSoupir, forKey: "angleSoupir") } }
    @Published private(set) var sonsImportes: [Son] = []

    // MARK: État affiché
    @Published private(set) var angleAffiche = 0
    @Published var avertissement: String?

    private let sonsLivresFermeture = Son.charger("triste")
    private let sonsLivresOuverture = Son.charger("heureux")
    var choixFermeture: [Son] { sonsLivresFermeture + sonsImportes }
    var choixOuverture: [Son] { sonsLivresOuverture + sonsImportes }
    let vitesseSoupir = 80.0  // °/s : rabattre plus vite que ça fait soupirer tout de suite

    private let capteur = CapteurCharniere()
    private let lecteur = Lecteur()
    private let volume = VolumeSysteme()
    private let luminosite = Luminosite()
    /// Les yeux sur le bureau.
    let fond = Fond()
    private var gardeVeille: GardeVeille?
    private var minuterie: Timer?

    // Détection
    private var ouverte = true
    private var sommet = 0.0
    private var creux = 0.0
    private var angleLisse = 0.0
    private var historique: [(t: TimeInterval, a: Double)] = []

    var capteurDisponible: Bool { capteur != nil }
    lazy var luminositeDisponible = luminosite.disponible

    init() {
        prefs.register(defaults: [
            "actif": true, "sonFermeture": Son.fermerParDefaut, "sonOuverture": Son.ouvrirParDefaut,
            "baisserSon": true, "baisserLuminosite": true, "angleSoupir": 75.0,
        ])
        actif = prefs.bool(forKey: "actif")
        sonFermeture = prefs.string(forKey: "sonFermeture")!
        sonOuverture = prefs.string(forKey: "sonOuverture")!
        baisserSon = prefs.bool(forKey: "baisserSon")
        baisserLuminosite = prefs.bool(forKey: "baisserLuminosite")
        angleSoupir = prefs.double(forKey: "angleSoupir")

        // Sons importés : [[id, nom]] dans les préférences, fichiers dans Application Support.
        let importes = prefs.array(forKey: "sonsImportes") as? [[String]] ?? []
        sonsImportes = importes.compactMap { e in
            // Sécurité : seulement « importe/<UUID> », pour qu'aucun chemin ne sorte du dossier des sons importés.
            guard e.count == 2, e[0].hasPrefix("importe/"),
                  let uuid = UUID(uuidString: String(e[0].dropFirst("importe/".count))) else { return nil }
            let url = Son.dossierImports.appendingPathComponent(uuid.uuidString + ".wav")
            return FileManager.default.fileExists(atPath: url.path) ? Son(id: e[0], url: url, nomPerso: e[1]) : nil
        }
        // Un son choisi qui n'existe plus (ancienne version, fichier effacé) : on revient au son livré.
        if !choixFermeture.contains(where: { $0.id == sonFermeture }) { sonFermeture = Son.fermerParDefaut }
        if !choixOuverture.contains(where: { $0.id == sonOuverture }) { sonOuverture = Son.ouvrirParDefaut }

        lecteur.precharger((choixFermeture + choixOuverture).map(\.url))
        gardeVeille = GardeVeille { [weak self] in
            MainActor.assumeIsolated { self?.lecteur.resteAJouer ?? 0 }
        }
        let centre = NSWorkspace.shared.notificationCenter
        centre.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.actif == true { self?.lecteur.demarrer() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.toutRestaurer() }
        }
        if actif { demarrer() }
    }

    // MARK: Sons

    private func url(_ id: String) -> URL? { (choixFermeture + choixOuverture).first { $0.id == id }?.url }

    func ecouter(_ id: String) { if let u = url(id) { lecteur.jouer(u) } }

    /// Importe un son choisi par la personne : il est préparé (silence coupé, raccourci, volume égalisé),
    /// rangé dans Application Support, puis choisi tout de suite pour la fermeture ou l'ouverture.
    func importer(pourOuverture: Bool) {
        let panneau = NSOpenPanel()
        panneau.allowedContentTypes = [.audio]
        panneau.allowsMultipleSelection = false
        panneau.message = L("Choose a short sound (a sigh, a yawn…)")
        NSApp.activate()
        guard panneau.runModal() == .OK, let source = panneau.url else { return }
        do {
            let uuid = UUID().uuidString
            try FileManager.default.createDirectory(at: Son.dossierImports, withIntermediateDirectories: true)
            let destination = Son.dossierImports.appendingPathComponent(uuid + ".wav")
            try Importeur.preparer(source, vers: destination)
            let son = Son(id: "importe/" + uuid, url: destination, nomPerso: source.deletingPathExtension().lastPathComponent)
            sonsImportes.append(son)
            prefs.set(sonsImportes.map { [$0.id, $0.nomPerso ?? ""] }, forKey: "sonsImportes")
            if pourOuverture { sonOuverture = son.id } else { sonFermeture = son.id }
            avertissement = nil
            ecouter(son.id)
        } catch {
            avertissement = String(format: L("Couldn't import this sound: %@"), error.localizedDescription)
        }
    }

    // MARK: Ouverture au démarrage

    var lanceAuDemarrage: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                avertissement = String(format: L("Couldn't change the login setting: %@"), error.localizedDescription)
            }
            objectWillChange.send()
        }
    }

    // MARK: Boucle

    private func demarrer() {
        guard let a = capteur?.angle() else { return }
        ouverte = true
        sommet = a; creux = a; angleLisse = a; historique = []
        angleAffiche = Int(a)
        lecteur.demarrer()
        dernierBrut = a
        derniereVariation = ProcessInfo.processInfo.systemUptime
        planifier(rapide: true)
    }

    // Économie d'énergie : 60 lectures/s quand l'écran bouge, 20 au repos (audio en pause).
    private var rapide = true
    private var dernierBrut = 0.0
    private var derniereVariation: TimeInterval = 0

    private func planifier(rapide: Bool) {
        self.rapide = rapide
        minuterie?.invalidate()
        let t = Timer(timeInterval: rapide ? 1.0 / 60.0 : 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        minuterie = t
    }

    private func arreter() {
        minuterie?.invalidate()
        minuterie = nil
        toutRestaurer()
        lecteur.arreter()
    }

    private func toutRestaurer() {
        volume.restaurer()
        luminosite.restaurer()
    }

    private func tick() {
        guard let a = capteur?.angle() else { return }
        let maintenant = ProcessInfo.processInfo.systemUptime

        // Au moindre mouvement : mode rapide et audio prêt. Après 2 s immobile : mode repos.
        if abs(a - dernierBrut) >= 1 {
            dernierBrut = a
            derniereVariation = maintenant
            if !rapide { lecteur.demarrer(); planifier(rapide: true) }
        } else if rapide, maintenant - derniereVariation > 2, lecteur.resteAJouer == 0 {
            lecteur.pause()
            planifier(rapide: false)
        }

        // Vitesse sur les 100 dernières ms (négative = l'écran se ferme)
        historique.append((maintenant, a))
        historique.removeAll { maintenant - $0.t > 0.1 }
        let vitesse = historique.count > 1
            ? (a - historique[0].a) / max(0.001, maintenant - historique[0].t) : 0

        // 1) Le soupir d'abord : rien ne doit le retarder.
        if ouverte {
            sommet = max(sommet, a)
            if sommet - a >= 3 && (a <= angleSoupir || vitesse <= -vitesseSoupir) {
                if let u = url(sonFermeture) { lecteur.jouer(u) }
                volume.geler(pendant: lecteur.resteAJouer)  // le soupir s'entend en entier avant que le son baisse
                fond.evenement(ouverture: false, duree: lecteur.resteAJouer)
                ouverte = false
                creux = a
            }
        } else {
            creux = min(creux, a)
            if a - creux >= 10 {
                volume.rendrePourOuverture()  // le son revient tout de suite pour entendre le soupir d'ouverture
                if let u = url(sonOuverture) { lecteur.jouer(u) }
                fond.evenement(ouverture: true, duree: lecteur.resteAJouer)
                ouverte = true
                sommet = a
            }
        }

        // 2) Son, luminosité et paupières baissent ensemble, graduellement, dès l'angle du soupir.
        angleLisse += (a - angleLisse) * 0.5  // lissage léger : suit l'écran sans traîner
        // Rampe courte : tout est fermé / silencieux environ 45° sous l'angle du soupir.
        let haut = angleSoupir + 12, bas = max(10, angleSoupir - 33)
        let facteur = min(1, max(0, (angleLisse - bas) / (haut - bas)))
        if baisserSon { volume.appliquer(facteur: facteur) }
        if baisserLuminosite { luminosite.appliquer(facteur: facteur) }
        fond.majFermeture(1 - facteur)  // les yeux se ferment avec l'écran

        let affiche = Int(angleLisse.rounded())
        if affiche != angleAffiche { angleAffiche = affiche }
    }

    func quitter() {
        toutRestaurer()
        NSApp.terminate(nil)
    }

    func aPropos() {
        NSApp.activate()
        let centre = NSMutableParagraphStyle()
        centre.alignment = .center
        let normal: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: centre,
                                                     .foregroundColor: NSColor.labelColor]
        let texte = NSMutableAttributedString(
            string: String(format: L("Designed by %@"), "Jean-Sébastien Daigle") + "\n", attributes: normal)
        var lien = normal
        lien[.link] = URL(string: "https://jsdaigle.com")!
        texte.append(NSAttributedString(string: "jsdaigle.com", attributes: lien))
        texte.append(NSAttributedString(string: "\n\n" + L("A homage to The Hitchhiker's Guide to the Galaxy by Douglas Adams, where doors sigh every time they open and close."),
                                        attributes: normal.merging([.foregroundColor: NSColor.secondaryLabelColor]) { $1 }))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: texte])
    }
}
