import AVFoundation
import IOKit.pwr_mgt

/// Joue les soupirs. Le moteur audio reste allumé tant que l'app est active,
/// pour que le son parte sans délai au moment où l'écran se rabat.
final class Lecteur {
    private let moteur = AVAudioEngine()
    private let joueur = AVAudioPlayerNode()
    private var tampons: [URL: AVAudioPCMBuffer] = [:]
    private var formatConnecte: AVAudioFormat?
    private var finPrevue = Date.distantPast

    init() {
        moteur.attach(joueur)
        // Sortie audio changée (écouteurs branchés, réveil…) : on relance.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: moteur, queue: .main
        ) { [weak self] _ in self?.demarrer() }
    }

    var resteAJouer: Double { max(0, finPrevue.timeIntervalSinceNow) }

    // Les nouvelles fonctions de macOS 27, avec un repli pour macOS 14 à 26.
    private func brancher(_ format: AVAudioFormat) {
        if #available(macOS 27, *) { try? moteur.connectNode(joueur, to: moteur.mainMixerNode, format: format) }
        else { moteur.connect(joueur, to: moteur.mainMixerNode, format: format) }
    }
    private func lancerJoueur() {
        if #available(macOS 27, *) { try? joueur.playAudio() } else { joueur.play() }
    }

    private func tampon(_ url: URL) -> AVAudioPCMBuffer? {
        if let t = tampons[url] { return t }
        guard let fichier = try? AVAudioFile(forReading: url),
              let t = AVAudioPCMBuffer(pcmFormat: fichier.processingFormat,
                                       frameCapacity: AVAudioFrameCount(fichier.length)),
              (try? fichier.read(into: t)) != nil
        else { return nil }
        tampons[url] = t
        return t
    }

    /// Charge les sons à l'avance pour qu'aucune lecture de fichier ne retarde le soupir.
    func precharger(_ urls: [URL]) { urls.forEach { _ = tampon($0) } }

    func demarrer() {
        if formatConnecte == nil, let t = tampons.values.first {
            brancher(t.format)
            formatConnecte = t.format
        }
        if !moteur.isRunning { try? moteur.start() }
        lancerJoueur()
    }

    /// Met l'audio en veille (garde tout chargé, redémarre en quelques millisecondes).
    func pause() { moteur.pause() }

    func arreter() {
        joueur.stop()
        moteur.stop()
    }

    func jouer(_ url: URL) {
        guard let t = tampon(url) else { return }
        if formatConnecte != t.format {
            moteur.stop()
            brancher(t.format)
            formatConnecte = t.format
        }
        if !moteur.isRunning { try? moteur.start() }
        joueur.stop()
        joueur.scheduleBuffer(t, at: nil)
        lancerJoueur()
        finPrevue = Date().addingTimeInterval(Double(t.frameLength) / t.format.sampleRate)
    }
}

/// Quand l'écran se ferme, macOS prévient les apps avant de s'endormir et attend
/// leur accord (jusqu'à 30 s). On ne donne l'accord qu'une fois le soupir fini.
final class GardeVeille {
    private let resteAJouer: () -> Double
    private var port: io_connect_t = 0
    private var notif: IONotificationPortRef?
    private var objet: io_object_t = 0

    init(resteAJouer: @escaping () -> Double) {
        self.resteAJouer = resteAJouer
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
            let reste = resteAJouer()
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

/// Prépare un son importé : WAV mono 44,1 kHz, silence coupé au début et à la fin,
/// raccourci à `dureeMax` avec un fondu, volume égalisé. (Même recette que sons/preparer_son.py.)
enum Importeur {
    enum Erreur: LocalizedError {
        case illisible, silencieux
        var errorDescription: String? {
            switch self {
            case .illisible: L("macOS can't read this audio file.")
            case .silencieux: L("This sound is silent.")
            }
        }
    }

    static func preparer(_ source: URL, vers destination: URL, dureeMax: Double = 2.5) throws {
        guard let fichier = try? AVAudioFile(forReading: source) else { throw Erreur.illisible }
        let sr = 44100.0
        guard let cible = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 1, interleaved: false),
              fichier.length > 0,
              // Sécurité : on ne lit que les 30 premières secondes (un fichier de plusieurs heures saturerait la mémoire).
              case let aLire = AVAudioFrameCount(min(fichier.length, AVAudioFramePosition(fichier.processingFormat.sampleRate * 30))),
              let entree = AVAudioPCMBuffer(pcmFormat: fichier.processingFormat, frameCapacity: aLire),
              let convertisseur = AVAudioConverter(from: fichier.processingFormat, to: cible)
        else { throw Erreur.illisible }
        try fichier.read(into: entree, frameCount: aLire)
        convertisseur.downmix = true  // stéréo → mono en mélangeant les canaux
        let capacite = AVAudioFrameCount(Double(entree.frameLength) * sr / fichier.processingFormat.sampleRate) + 4096
        guard let sortie = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: capacite) else { throw Erreur.illisible }
        var donne = false
        var erreur: NSError?
        convertisseur.convert(to: sortie, error: &erreur) { _, statut in
            if donne { statut.pointee = .endOfStream; return nil }
            donne = true
            statut.pointee = .haveData
            return entree
        }
        if let erreur { throw erreur }
        guard let canal = sortie.floatChannelData?[0] else { throw Erreur.illisible }
        var s = Array(UnsafeBufferPointer(start: canal, count: Int(sortie.frameLength)))

        guard let pic = s.map({ abs($0) }).max(), pic > 0.0005 else { throw Erreur.silencieux }
        let seuil = 0.04 * pic
        let debut = max(0, (s.firstIndex { abs($0) > seuil } ?? 0) - Int(sr * 0.015))
        let fin = min(s.count, (s.lastIndex { abs($0) > seuil * 0.5 } ?? s.count - 1) + Int(sr * 0.08))
        s = Array(s[debut..<max(debut + 1, fin)])
        let coupe = Double(s.count) > sr * dureeMax
        if coupe { s = Array(s.prefix(Int(sr * dureeMax))) }
        let fondu = min(s.count, Int(sr * (coupe ? 0.25 : 0.02)))
        for k in 0..<fondu { s[s.count - 1 - k] *= Float(k) / Float(fondu) }
        let entreeFondu = min(s.count, Int(sr * 0.004))
        for k in 0..<entreeFondu { s[k] *= Float(k) / Float(entreeFondu) }
        let nouveauPic = s.map { abs($0) }.max() ?? 1
        let gain = 0.89 / max(nouveauPic, 0.0001)

        let reglages: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let fichierSortie = try AVAudioFile(forWriting: destination, settings: reglages,
                                            commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let tampon = AVAudioPCMBuffer(pcmFormat: fichierSortie.processingFormat,
                                            frameCapacity: AVAudioFrameCount(s.count)),
              let ecriture = tampon.floatChannelData?[0]
        else { throw Erreur.illisible }
        for i in 0..<s.count { ecriture[i] = s[i] * gain }
        tampon.frameLength = AVAudioFrameCount(s.count)
        try fichierSortie.write(from: tampon)
    }
}
