import AppKit
import CoreGraphics
import SwiftUI

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }

    var estSombre: Bool {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent < 0.45
    }
}

/// Le fond d'écran vivant : une fenêtre au niveau du bureau (sous les icônes) sur l'écran choisi,
/// avec des yeux au centre qui clignent, suivent la souris, s'endorment, sifflent et soupirent.
@MainActor
final class Fond: ObservableObject {
    private let prefs = UserDefaults.standard
    private let apercu: Bool  // vrai pour les captures : pas de fenêtres ni de minuterie

    // MARK: Réglages (enregistrés)
    @Published var actif: Bool { didSet { sauver(actif, "fondActif"); appliquer() } }
    @Published var couleurHex: String { didSet { sauver(couleurHex, "fondCouleur") } }
    /// Couleur des pixels imposée (« » = automatique : noir sur clair, blanc sur foncé).
    @Published var encreHex: String { didSet { sauver(encreHex, "fondEncre") } }
    @Published var cligne: Bool { didSet { sauver(cligne, "fondCligne") } }
    @Published var suitSouris: Bool { didSet { sauver(suitSouris, "fondSuitSouris") } }
    @Published var fermeYeux: Bool { didSet { sauver(fermeYeux, "fondFermeYeux") } }
    @Published var sendort: Bool { didSet { sauver(sendort, "fondSendort") } }
    @Published var siffle: Bool { didSet { sauver(siffle, "fondSiffle") } }
    @Published var bouche: Bool { didSet { sauver(bouche, "fondBouche") } }
    @Published var sourcils: Bool { didSet { sauver(sourcils, "fondSourcils") } }
    /// L'écran où vivent les yeux (vide = l'écran principal, celui de la barre des menus).
    @Published var ecranID: String { didSet { sauver(ecranID, "fondEcran"); appliquer() } }

    /// Ce qui est dessiné en ce moment.
    @Published var visage = Visage()

    /// Les couleurs proposées : fond + pixels. Les foncées sont « renversées » (pixels clairs).
    static let couleurs: [(nom: LocalizedStringKey, fond: String, encre: String)] = [
        ("Sky", "#BFE0F5", ""), ("Lavender", "#CFC7F2", ""), ("Peach", "#F8CFB5", ""),
        ("Mint", "#BFE6D3", ""), ("Lemon", "#F6EBA8", ""), ("Gray", "#D9D9DE", ""),
        ("Night", "#23283D", ""), ("Charcoal", "#1C1C1E", ""), ("Deep purple", "#2E2346", ""),
        ("Retro green", "#9BBC0F", "#0F380F"),   // l'écran vert des consoles portables des années 90
    ]

    func choisir(_ c: (nom: LocalizedStringKey, fond: String, encre: String)) { couleurHex = c.fond; encreHex = c.encre }
    func estChoisie(_ c: (nom: LocalizedStringKey, fond: String, encre: String)) -> Bool {
        couleurHex == c.fond && encreHex == c.encre
    }
    var couleurPerso: Bool { !Fond.couleurs.contains { estChoisie($0) } }
    var encre: Color? { encreHex.isEmpty ? nil : Color(hex: encreHex) }

    var couleur: Color { Color(hex: couleurHex) }
    // MARK: Sélecteur de couleurs d'Apple (NSColorPanel)

    private lazy var observateurCouleur = ObservateurCouleur { [weak self] c in
        MainActor.assumeIsolated {
            self?.couleurHex = Color(nsColor: c).hex
            self?.encreHex = ""  // pixels automatiques : noir ou blanc selon la couleur
        }
    }

    func ouvrirSelecteurCouleurs() {
        let panneau = NSColorPanel.shared
        panneau.showsAlpha = false
        panneau.isContinuous = true
        panneau.color = NSColor(couleur)
        panneau.setTarget(observateurCouleur)
        panneau.setAction(#selector(ObservateurCouleur.changer(_:)))
        NSApp.activate()
        panneau.orderFront(nil)
    }

    // MARK: État interne de l'animation
    private var fenetres: [NSWindow] = []
    private var centreYeuxPrincipal = CGPoint.zero  // en coordonnées écran (origine en bas à gauche)
    private var minuterie: Timer?
    private var dernierTick: TimeInterval = 0
    private var etatTemporaire: EtatVisage?
    private var finEtat: TimeInterval = 0
    private var prochainClignement: TimeInterval = 0
    private var prochainSifflement: TimeInterval = 0
    private var fermetureEcran = 0.0

    init(apercu: Bool = false) {
        self.apercu = apercu
        prefs.register(defaults: [
            "fondActif": false, "fondCouleur": "#BFE0F5", "fondEncre": "",
            "fondCligne": true, "fondSuitSouris": true, "fondFermeYeux": true, "fondSendort": true, "fondSiffle": true, "fondBouche": true, "fondSourcils": true, "fondEcran": "",
        ])
        actif = prefs.bool(forKey: "fondActif")
        couleurHex = prefs.string(forKey: "fondCouleur")!
        encreHex = prefs.string(forKey: "fondEncre") ?? ""
        cligne = prefs.bool(forKey: "fondCligne")
        suitSouris = prefs.bool(forKey: "fondSuitSouris")
        fermeYeux = prefs.bool(forKey: "fondFermeYeux")
        sendort = prefs.bool(forKey: "fondSendort")
        siffle = prefs.bool(forKey: "fondSiffle")
        bouche = prefs.bool(forKey: "fondBouche")
        sourcils = prefs.bool(forKey: "fondSourcils")
        ecranID = prefs.string(forKey: "fondEcran") ?? ""
        guard !apercu else { return }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appliquer() }
        }
        appliquer()
    }

    private func sauver(_ valeur: Any, _ cle: String) { if !apercu { prefs.set(valeur, forKey: cle) } }

    // MARK: Fenêtres au niveau du bureau

    private func appliquer() {
        guard !apercu else { return }
        fenetres.forEach { $0.orderOut(nil) }
        fenetres = []
        minuterie?.invalidate()
        minuterie = nil
        guard actif else { return }

        if let ecran = Fond.ecran(ecranID) {
            let f = NSWindow(contentRect: ecran.frame, styleMask: .borderless, backing: .buffered, defer: false)
            f.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            f.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            f.ignoresMouseEvents = true
            f.hasShadow = false
            f.isReleasedWhenClosed = false
            f.backgroundColor = .clear
            f.contentView = NSHostingView(rootView: VueFond(fond: self))
            f.setFrame(ecran.frame, display: true)
            f.orderFront(nil)
            fenetres.append(f)
            centreYeuxPrincipal = CGPoint(x: ecran.frame.midX, y: ecran.frame.midY)
        }
        let maintenant = ProcessInfo.processInfo.systemUptime
        dernierTick = maintenant
        prochainClignement = maintenant + 2
        prochainSifflement = maintenant + .random(in: 30...60)
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        minuterie = t
    }

    static func largeurYeux(_ largeurEcran: CGFloat) -> CGFloat { min(largeurEcran * 0.357, 544) }  // 15 % plus petit qu'avant (0,42 / 640)

    // MARK: Écrans

    static func identifiant(_ ecran: NSScreen) -> String {
        "\((ecran.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0)"
    }

    /// L'écran choisi, ou l'écran principal s'il n'est plus branché.
    static func ecran(_ id: String) -> NSScreen? {
        NSScreen.screens.first { identifiant($0) == id } ?? NSScreen.screens.first
    }

    /// Les écrans branchés, pour le menu (« » = principal).
    var ecrans: [(id: String, nom: String)] {
        NSScreen.screens.map { (Fond.identifiant($0), $0.localizedName) }
    }

    /// L'identifiant réellement utilisé (le principal si le choix n'existe plus).
    var ecranAffiche: String { Fond.ecran(ecranID).map(Fond.identifiant) ?? "" }

    // MARK: Ce que le moteur lui dit

    /// 0 = écran ouvert normalement, 1 = presque fermé.
    func majFermeture(_ f: Double) { fermetureEcran = (f * 50).rounded() / 50 }

    /// Un soupir vient de partir (fermeture ou ouverture de l'écran).
    func evenement(ouverture: Bool, duree: Double) {
        let t = ProcessInfo.processInfo.systemUptime
        // Lunatique : triste quand on la ferme, ravie quand on l'ouvre.
        etatTemporaire = ouverture ? .heureuse : .soupire
        finEtat = t + max(duree, ouverture ? 2.5 : 1.5)
    }

    // MARK: Animation (30 images/s, seulement quand le bureau est visible)

    private func secondesSansActivite() -> Double {
        [CGEventType.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .flagsChanged]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? 0
    }

    private func regardVersSouris() -> CGPoint {
        let souris = NSEvent.mouseLocation
        let dx = souris.x - centreYeuxPrincipal.x, dy = souris.y - centreYeuxPrincipal.y
        let distance = max(1, hypot(dx, dy))
        let force = min(distance / 300, 1)  // 0 = souris sur les yeux, 1 = loin
        // De -1 à 1. y inversé : à l'écran on monte, dans le dessin y descend.
        // Arrondi pour éviter de redessiner pour un pixel.
        return CGPoint(x: (dx / distance * force * 20).rounded() / 20, y: (-dy / distance * force * 20).rounded() / 20)
    }

    private func tick() {
        let t = ProcessInfo.processInfo.systemUptime
        let dt = t - dernierTick
        dernierTick = t
        guard fenetres.contains(where: { $0.occlusionState.contains(.visible) }) else { return }

        if etatTemporaire != nil && t > finEtat { etatTemporaire = nil }
        let dort = sendort && secondesSansActivite() > 300

        if t > prochainClignement {
            if cligne && etatTemporaire == nil && !dort { etatTemporaire = .cligne; finEtat = t + 0.14 }
            prochainClignement = t + .random(in: 2.5...7)
        }
        if t > prochainSifflement {
            if siffle && etatTemporaire == nil && !dort {
                etatTemporaire = .siffle; finEtat = t + 3.5
            }
            prochainSifflement = t + .random(in: 40...90)
        }

        var v = visage
        v.couleurFond = couleur
        v.couleurEncre = encre
        v.avecBouche = bouche
        v.avecSourcils = sourcils
        v.etat = dort ? .dort : (etatTemporaire ?? .normal)
        v.bouche = .trait
        v.regard = suitSouris ? regardVersSouris() : .zero
        v.fermeture = fermeYeux ? fermetureEcran : 0
        if v.etat == .dort || v.etat == .siffle { v.phase += dt } else { v.phase = 0 }
        if v != visage { visage = v }
    }

}

/// Ce qu'affiche chaque fenêtre de bureau : la couleur de fond et les yeux au centre.
struct VueFond: View {
    @ObservedObject var fond: Fond

    var body: some View {
        Canvas { ctx, taille in
            ctx.fill(Path(CGRect(origin: .zero, size: taille)), with: .color(fond.couleur))
            var v = fond.visage
            v.couleurFond = fond.couleur  // la couleur change tout de suite, même entre deux images
            v.couleurEncre = fond.encre
            Dessin.yeux(ctx, centre: CGPoint(x: taille.width / 2, y: taille.height / 2),
                        largeur: Fond.largeurYeux(taille.width), v: v)
        }
        .ignoresSafeArea()
    }
}

/// Reçoit les changements du sélecteur de couleurs d'Apple.
final class ObservateurCouleur: NSObject {
    private let quand: (NSColor) -> Void
    init(quand: @escaping (NSColor) -> Void) { self.quand = quand }
    @objc func changer(_ panneau: NSColorPanel) { quand(panneau.color) }
}
