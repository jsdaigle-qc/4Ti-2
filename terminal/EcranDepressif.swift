// Porte Soupirante (nom provisoire)
// Lit l'angle de l'écran du MacBook (capteur de charnière) et :
//   1. soupire quand on rabat l'écran ;
//   2. baisse le volume de la musique (Spotify / Musique) à mesure que l'écran descend,
//      puis le remet comme avant quand on le relève.
//
// Pour que le soupir soit entendu même si on ferme vite :
//   - le capteur est lu 60 fois par seconde et le son part dès que la fermeture commence ;
//   - le moteur audio reste allumé en permanence, donc le son démarre sans délai ;
//   - quand macOS veut s'endormir (écran fermé), on lui demande d'attendre la fin du soupir.
//
// Compiler : ./construire.sh     Lancer : ./ecran-depressif   (Ctrl-C pour quitter)

import AppKit
import AVFoundation
import Foundation
import IOKit.hid
import IOKit.pwr_mgt

// MARK: - Réglages (modifiables en ligne de commande, voir --aide)

let dossierApp = URL(fileURLWithPath: CommandLine.arguments[0])
    .resolvingSymlinksInPath().deletingLastPathComponent()
let dossierSons = dossierApp.deletingLastPathComponent().appendingPathComponent("sons/triste")

struct Reglages {
    var son: URL = dossierSons.appendingPathComponent("soupir-las.wav")
    var angleSoupir = 75.0     // soupire quand l'écran descend sous cet angle…
    var vitesseSoupir = 80.0   // …ou tout de suite si on le rabat plus vite que ça (°/s)
    var angleHaut = 95.0       // au-dessus : musique à son volume normal
    var angleBas = 25.0        // en dessous : musique au volume minimum
    var volumeMin = 0.0        // fraction du volume d'origine gardée en bas (0 = silence)
    var volumeSysteme = false  // true : baisse le volume général du Mac au lieu des apps
    var ecouterSeulement = false
}

func soupirsDisponibles() -> [String] {
    let fichiers = (try? FileManager.default.contentsOfDirectory(atPath: dossierSons.path)) ?? []
    return fichiers.filter { $0.hasSuffix(".wav") }.map { String($0.dropLast(4)) }.sorted()
}

func lireReglages() -> Reglages {
    var r = Reglages()
    var args = Array(CommandLine.arguments.dropFirst())
    func valeur(_ nom: String) -> String {
        guard !args.isEmpty else { print("Valeur manquante pour \(nom)"); exit(1) }
        return args.removeFirst()
    }
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--soupir":
            let nom = valeur(a)
            guard soupirsDisponibles().contains(nom) else {
                print("Soupir inconnu : \(nom). Choix : \(soupirsDisponibles().joined(separator: ", "))")
                exit(1)
            }
            r.son = dossierSons.appendingPathComponent(nom + ".wav")
        case "--son": r.son = URL(fileURLWithPath: (valeur(a) as NSString).expandingTildeInPath)
        case "--angle": r.angleSoupir = Double(valeur(a)) ?? r.angleSoupir
        case "--vitesse": r.vitesseSoupir = Double(valeur(a)) ?? r.vitesseSoupir
        case "--haut": r.angleHaut = Double(valeur(a)) ?? r.angleHaut
        case "--bas": r.angleBas = Double(valeur(a)) ?? r.angleBas
        case "--volume-min": r.volumeMin = (Double(valeur(a)) ?? 0) / 100
        case "--systeme": r.volumeSysteme = true
        case "--ecouter": r.ecouterSeulement = true
        case "--liste":
            print("Soupirs disponibles :\n  " + soupirsDisponibles().joined(separator: "\n  "))
            exit(0)
        case "--aide", "-h":
            print("""
            Usage : ecran-depressif [options]
              --soupir NOM       soupir à utiliser (voir --liste)        défaut : soupir-las
              --son FICHIER      ou ton propre son (wav, mp3, aiff…)
              --ecouter          joue le soupir une fois et quitte
              --angle DEGRÉS     soupire quand l'écran passe sous cet angle   défaut : 75
              --vitesse DEG/S    soupire tout de suite si on ferme plus vite  défaut : 80
              --haut DEGRÉS      angle où la musique est à 100 %              défaut : 95
              --bas DEGRÉS       angle où la musique est au minimum           défaut : 25
              --volume-min PCT   % du volume gardé tout en bas                défaut : 0
              --systeme          baisse le volume général du Mac (au lieu de Spotify/Musique)
            """)
            exit(0)
        default: print("Option inconnue : \(a)  (essaie --aide)"); exit(1)
        }
    }
    return r
}

// MARK: - Capteur d'angle de l'écran

final class CapteurCharniere {
    private let manager: IOHIDManager  // gardé en vie : s'il est libéré, le capteur se ferme
    private let appareil: IOHIDDevice

    init?() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDOptionsType(kIOHIDOptionsTypeNone))
        // Capteur « lid angle » d'Apple : page d'usage Sensor (0x20), usage Orientation (0x8A)
        let critere: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC, kIOHIDProductIDKey: 0x8104,
            kIOHIDPrimaryUsagePageKey: 0x20, kIOHIDPrimaryUsageKey: 0x8A,
        ]
        IOHIDManagerSetDeviceMatching(manager, critere as CFDictionary)
        IOHIDManagerOpen(manager, IOHIDOptionsType(kIOHIDOptionsTypeNone))
        guard let appareils = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              let a = appareils.first,
              IOHIDDeviceOpen(a, IOHIDOptionsType(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        else { return nil }
        appareil = a
    }

    /// Angle en degrés (0 = fermé, ~180 = à plat), ou nil si la lecture échoue.
    func angle() -> Double? {
        var tampon = [UInt8](repeating: 0, count: 8)
        var longueur = CFIndex(tampon.count)
        let r = IOHIDDeviceGetReport(appareil, kIOHIDReportTypeFeature, 1, &tampon, &longueur)
        guard r == kIOReturnSuccess, longueur >= 3 else { return nil }
        return Double(UInt16(tampon[1]) | UInt16(tampon[2]) << 8)
    }
}

// MARK: - Lecteur de soupir (toujours prêt, sans délai au démarrage)

final class Lecteur {
    private let moteur = AVAudioEngine()
    private let joueur = AVAudioPlayerNode()
    private let tampon: AVAudioPCMBuffer
    private var finPrevue = Date.distantPast

    init?(url: URL) {
        guard let fichier = try? AVAudioFile(forReading: url),
              let t = AVAudioPCMBuffer(pcmFormat: fichier.processingFormat,
                                       frameCapacity: AVAudioFrameCount(fichier.length)),
              (try? fichier.read(into: t)) != nil
        else { return nil }
        tampon = t
        moteur.attach(joueur)
        try? moteur.connectNode(joueur, to: moteur.mainMixerNode, format: t.format)
        // Si la sortie audio change (écouteurs branchés…), on relance le moteur.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: moteur, queue: .main
        ) { [weak self] _ in self?.demarrer() }
        demarrer()
    }

    private func demarrer() {
        try? moteur.connectNode(joueur, to: moteur.mainMixerNode, format: tampon.format)
        try? moteur.start()
        try? joueur.playAudio()
    }

    var duree: Double { Double(tampon.frameLength) / tampon.format.sampleRate }
    var resteAJouer: Double { max(0, finPrevue.timeIntervalSinceNow) }

    func jouer() {
        if !moteur.isRunning { demarrer() }
        joueur.stop()
        joueur.scheduleBuffer(tampon, at: nil)
        try? joueur.playAudio()
        finPrevue = Date().addingTimeInterval(duree)
    }
}

// MARK: - Volume de la musique

final class Musique {
    private let systeme: Bool
    private var volumesOrigine: [String: Int] = [:]  // app -> volume avant qu'on y touche
    private var derniersEnvoyes: [String: Int] = [:]
    private var refusees = Set<String>()  // apps que macOS nous interdit de contrôler

    private static let apps = [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")]

    init(systeme: Bool) { self.systeme = systeme }

    /// Cibles actives : le volume système, ou les apps de musique ouvertes (et autorisées).
    private func cibles() -> [String] {
        if systeme { return ["systeme"] }
        return Musique.apps.compactMap { nom, id in
            refusees.contains(nom)
                || NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty ? nil : nom
        }
    }

    private func script(_ source: String, cible: String) -> NSAppleEventDescriptor? {
        var erreur: NSDictionary?
        let resultat = NSAppleScript(source: source)?.executeAndReturnError(&erreur)
        if let e = erreur, (e[NSAppleScript.errorNumber] as? Int) == -1743 {
            // On n'insiste pas : réessayer 60 fois par seconde ralentirait la détection.
            refusees.insert(cible)
            print("\n⚠️  macOS refuse le contrôle de \(cible). Autorise ton Terminal dans "
                + "Réglages Système › Confidentialité et sécurité › Automatisation, puis relance.")
        }
        return resultat
    }

    private func lireVolume(_ cible: String) -> Int? {
        let src = cible == "systeme"
            ? "output volume of (get volume settings)"
            : "tell application \"\(cible)\" to get sound volume"
        return script(src, cible: cible).map { Int($0.int32Value) }
    }

    private func ecrireVolume(_ cible: String, _ v: Int) {
        let src = cible == "systeme"
            ? "set volume output volume \(v)"
            : "tell application \"\(cible)\" to set sound volume to \(v)"
        _ = script(src, cible: cible)
    }

    /// facteur : 1 = volume normal, 0 = volume minimum.
    func appliquer(facteur: Double) {
        if facteur >= 1 { restaurer(); return }
        for cible in cibles() {
            if volumesOrigine[cible] == nil {
                guard let v = lireVolume(cible) else { continue }
                volumesOrigine[cible] = v
            }
            let cibleVol = Int((Double(volumesOrigine[cible]!) * facteur).rounded())
            // N'envoie une commande que si ça change assez (AppleScript n'est pas gratuit)
            if let dernier = derniersEnvoyes[cible], abs(dernier - cibleVol) < 3, cibleVol != 0 { continue }
            if derniersEnvoyes[cible] == cibleVol { continue }
            ecrireVolume(cible, cibleVol)
            derniersEnvoyes[cible] = cibleVol
        }
    }

    func restaurer() {
        for (cible, v) in volumesOrigine { ecrireVolume(cible, v) }
        volumesOrigine.removeAll()
        derniersEnvoyes.removeAll()
    }

    func volumeAffiche() -> String {
        guard let (cible, origine) = volumesOrigine.first, let v = derniersEnvoyes[cible], origine > 0 else {
            return "100 %"
        }
        return "\(Int(Double(v) / Double(origine) * 100)) %"
    }
}

// MARK: - Programme principal

let reglages = lireReglages()

guard let lecteur = Lecteur(url: reglages.son) else {
    print("Son introuvable ou illisible : \(reglages.son.path)")
    exit(1)
}

if reglages.ecouterSeulement {
    print("🔊 \(reglages.son.lastPathComponent) (\(String(format: "%.1f", lecteur.duree)) s)")
    lecteur.jouer()
    RunLoop.main.run(until: Date().addingTimeInterval(lecteur.duree + 0.3))
    exit(0)
}

guard let capteur = CapteurCharniere(), let angleDepart = capteur.angle() else {
    print("Impossible de lire le capteur d'angle de l'écran. Ce Mac n'en a peut-être pas "
        + "(il faut un MacBook Pro 2019+ ou un MacBook Air M2+).")
    exit(1)
}

let musique = Musique(systeme: reglages.volumeSysteme)

// --- Faire attendre la mise en veille jusqu'à la fin du soupir ---
// Quand l'écran se ferme, macOS prévient les apps avant de s'endormir et attend
// leur accord (jusqu'à 30 s). On donne l'accord seulement une fois le soupir fini.
final class GardeVeille {
    private let lecteur: Lecteur
    private var port: io_connect_t = 0
    private var notif: IONotificationPortRef?
    private var objet: io_object_t = 0

    init(lecteur: Lecteur) {
        self.lecteur = lecteur
        let contexte = Unmanaged.passUnretained(self).toOpaque()
        port = IORegisterForSystemPower(contexte, &notif, { contexte, _, type, argument in
            guard let contexte else { return }
            Unmanaged<GardeVeille>.fromOpaque(contexte).takeUnretainedValue()
                .recevoir(type: type, id: Int(bitPattern: argument))
        }, &objet)
        if port != 0, let n = notif {
            CFRunLoopAddSource(CFRunLoopGetMain(),
                               IONotificationPortGetRunLoopSource(n).takeUnretainedValue(), .defaultMode)
        }
    }

    private func recevoir(type: UInt32, id: Int) {
        switch type {
        case 0xE000_0270:  // kIOMessageCanSystemSleep : veille par inactivité, on laisse faire
            IOAllowPowerChange(port, id)
        case 0xE000_0280:  // kIOMessageSystemWillSleep : l'écran vient de se fermer
            let reste = lecteur.resteAJouer
            if reste > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + min(reste + 0.15, 3)) { [port] in
                    IOAllowPowerChange(port, id)
                }
            } else {
                IOAllowPowerChange(port, id)
            }
        default: break
        }
    }
}
let gardeVeille = GardeVeille(lecteur: lecteur)

// --- Détection de la fermeture ---
// Soupire une fois quand l'écran descend sous `angleSoupir`, ou tout de suite si on le
// rabat d'un coup (vitesse). Se réarme quand on relève l'écran.
var arme = true
var sommet = angleDepart
var creux = angleDepart
var angleLisse = angleDepart
var historique: [(t: TimeInterval, a: Double)] = []
var derniereLigne = ""

func quitter() {
    musique.restaurer()
    print("\nVolume remis comme avant. Bye 👋")
    exit(0)
}
signal(SIGINT, SIG_IGN)
let surCtrlC = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
surCtrlC.setEventHandler(handler: quitter)
surCtrlC.resume()
signal(SIGTERM, SIG_IGN)
let surTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
surTerm.setEventHandler(handler: quitter)
surTerm.resume()

print("Porte Soupirante active. Rabats l'écran pour voir… (Ctrl-C pour quitter)")
print("Soupir : \(reglages.son.lastPathComponent) (\(String(format: "%.1f", lecteur.duree)) s)   "
    + "Musique : " + (reglages.volumeSysteme ? "volume système" : "Spotify / Musique")
    + "   Soupire sous \(Int(reglages.angleSoupir))° ou à plus de \(Int(reglages.vitesseSoupir))°/s")

let minuterie = Timer(timeInterval: 1.0 / 60.0, repeats: true) { _ in
    guard let angle = capteur.angle() else { return }
    let maintenant = ProcessInfo.processInfo.systemUptime

    // Vitesse sur les 100 dernières ms (négative = l'écran se ferme)
    historique.append((maintenant, angle))
    historique.removeAll { maintenant - $0.t > 0.1 }
    let vitesse = historique.count > 1
        ? (angle - historique[0].a) / max(0.001, maintenant - historique[0].t) : 0

    // 1) Le soupir d'abord : rien ne doit le retarder.
    if arme {
        sommet = max(sommet, angle)
        let descente = sommet - angle
        let rabatVite = vitesse <= -reglages.vitesseSoupir && descente >= 3
        let passeSousSeuil = angle <= reglages.angleSoupir && descente >= 3
        if rabatVite || passeSousSeuil {
            lecteur.jouer()
            arme = false
            creux = angle
            print(String(format: "\r😮‍💨 Soupir à %.0f° (%.0f°/s)                    ", angle, vitesse))
            derniereLigne = ""
        }
    } else {
        creux = min(creux, angle)
        if angle - creux >= 12 {
            arme = true
            sommet = angle
        }
    }

    // 2) Ensuite la musique, qui baisse doucement avec l'angle.
    angleLisse += (angle - angleLisse) * 0.3
    let plage = max(1, reglages.angleHaut - reglages.angleBas)
    let ratio = min(1, max(0, (angleLisse - reglages.angleBas) / plage))
    musique.appliquer(facteur: reglages.volumeMin + (1 - reglages.volumeMin) * ratio)

    let ligne = String(format: "\rAngle : %5.1f°   Musique : %-6@", angleLisse, musique.volumeAffiche() as NSString)
    if ligne != derniereLigne {
        print(ligne, terminator: "")
        fflush(stdout)
        derniereLigne = ligne
    }
}
RunLoop.main.add(minuterie, forMode: .common)
RunLoop.main.run()
