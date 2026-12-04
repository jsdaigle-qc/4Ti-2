import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

/// Baisse le volume de tout le Mac en glissant doucement, puis le remet comme avant.
/// Passe directement par Core Audio (rapide, par pas de 1 %) : aucune permission nécessaire.
final class VolumeSysteme {
    private var origine: Float?          // volume avant qu'on y touche (0 à 1)
    private var courant: Float = 0       // volume en train de glisser
    private var ecrit: Float = -1        // dernier volume envoyé au Mac
    private var dernierAppel: TimeInterval = 0
    private var gelJusqua: TimeInterval = 0
    private var suspendu = false
    private let file = DispatchQueue(label: "volume")  // écritures hors du fil principal

    // Vitesses de glissement, en part du volume maximal par seconde.
    private let descente: Float = 1.2    // 0 → 100 % en un peu moins d'une seconde
    private let montee: Float = 2.5      // remonte vite (soupir d'ouverture)

    private var adresse = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private func sortie() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var taille = UInt32(MemoryLayout<AudioDeviceID>.size)
        var adr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille, &id)
        return id
    }

    private func lire() -> Float? {
        var v = Float32(0)
        var taille = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(sortie(), &adresse, 0, nil, &taille, &v) == noErr ? v : nil
    }

    private func ecrire(_ v: Float) {
        ecrit = v
        var adr = adresse
        file.async { [self] in
            var x = Float32(v)
            AudioObjectSetPropertyData(sortie(), &adr, 0, nil, UInt32(MemoryLayout<Float32>.size), &x)
        }
    }

    /// facteur : 1 = volume normal, 0 = silence. Appelé à chaque lecture de l'angle.
    func appliquer(facteur: Double) {
        let t = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(0.1, t - dernierAppel))
        dernierAppel = t
        if facteur >= 1 { suspendu = false }

        if origine == nil {
            guard facteur < 1, !suspendu, let v = lire() else { return }
            origine = v; courant = v; ecrit = v
        }
        guard let o = origine else { return }

        var cible = suspendu ? o : o * Float(facteur)
        if t < gelJusqua { cible = max(cible, courant) }  // pendant le soupir de fermeture : ne baisse pas
        let pas = (cible > courant ? montee : descente) * dt
        courant += max(-pas, min(pas, cible - courant))

        if abs(courant - ecrit) >= 0.01 || (courant == cible && courant != ecrit) { ecrire(courant) }
        // Revenu au volume d'origine avec l'écran relevé : on rend la main.
        if facteur >= 1 && abs(courant - o) < 0.002 { origine = nil }
    }

    /// Pendant le soupir de fermeture, le volume ne baisse plus : le soupir s'entend en entier.
    func geler(pendant duree: Double) { gelJusqua = ProcessInfo.processInfo.systemUptime + duree }

    /// À l'ouverture, le son remonte vite (pour entendre le soupir d'ouverture)
    /// et ne rebaisse pas avant que l'écran soit complètement relevé.
    func rendrePourOuverture() { suspendu = true }

    /// Remet le volume d'origine tout de suite (pause, quitter).
    func restaurer() {
        guard let o = origine else { return }
        ecrire(o)
        origine = nil
    }
}

/// Baisse la luminosité de l'écran intégré, puis la remet comme avant.
/// Utilise DisplayServices, le framework privé qu'utilise macOS pour les touches de luminosité.
final class Luminosite {
    private typealias Lire = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Ecrire = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private let lire: Lire?
    private let ecrire: Ecrire?
    private var origine: Float?
    private var dernier: Float?

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        lire = dlsym(h, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Lire.self) }
        ecrire = dlsym(h, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Ecrire.self) }
    }

    /// L'écran intégré du MacBook (pas un écran externe).
    private var ecranIntegre: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var nombre: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &nombre)
        return ids.prefix(Int(nombre)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    func valeur() -> Float? {
        guard let lire, let ecran = ecranIntegre else { return nil }
        var v: Float = 0
        return lire(ecran, &v) == 0 ? v : nil
    }

    var disponible: Bool { ecrire != nil && valeur() != nil }

    /// facteur : 1 = luminosité normale, 0 = presque noir.
    func appliquer(facteur: Double) {
        if facteur >= 1 { restaurer(); return }
        guard let ecrire, let ecran = ecranIntegre else { return }
        if origine == nil { origine = valeur() }
        guard let o = origine else { return }
        let cible = o * Float(0.05 + 0.95 * facteur)
        if let d = dernier, abs(d - cible) < 0.01 { return }
        _ = ecrire(ecran, cible)
        dernier = cible
    }

    func restaurer() {
        guard let o = origine else { return }
        if let ecrire, let ecran = ecranIntegre { _ = ecrire(ecran, o) }
        origine = nil
        dernier = nil
    }
}
