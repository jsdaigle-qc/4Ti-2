import AppKit
import SwiftUI

/// Les icônes de 4Ti-2 : une paire d'yeux en pixels noirs, comme sur le bureau.
enum Icones {
    static let ciel = NSColor(red: 0.75, green: 0.88, blue: 0.96, alpha: 1)       // #BFE0F5
    static let cielFonce = NSColor(red: 0.62, green: 0.80, blue: 0.93, alpha: 1)
    static let encre = NSColor(white: 0.067, alpha: 1)

    /// Petit œil de 6 × 6 pixels pour les petites tailles (barre des menus, logo du menu, icône 16–64 px).
    static let petitOeil = [
        ".####.",
        "#....#",
        "#.##.#",
        "#.##.#",
        "#....#",
        ".####.",
    ]
    static let ecartPetits = 2   // pixels entre les deux petits yeux
    static let ecartGrands = 3   // pixels entre les deux grands yeux

    typealias Pixel = (i: Int, j: Int)

    /// Deux petits yeux côte à côte : 14 × 6 pixels.
    static let paireMini: (cases: [Pixel], largeur: Int, hauteur: Int) = {
        let un: [Pixel] = petitOeil.enumerated().flatMap { j, l in
            l.enumerated().compactMap { i, c -> Pixel? in c == "#" ? (i: i, j: j) : nil }
        }
        let w = petitOeil[0].count
        return (un + un.map { (i: $0.i + w + ecartPetits, j: $0.j) }, 2 * w + ecartPetits, petitOeil.count)
    }()

    /// Deux grands yeux (ceux du bureau, 9 × 11) côte à côte : 21 × 11 pixels.
    static let paireGrande: (cases: [Pixel], largeur: Int, hauteur: Int) = {
        let un: [Pixel] = PixelArt.oeil().map { (i: $0.i, j: $0.j) }
        let w = PixelArt.EW
        return (un + un.map { (i: $0.i + w + ecartGrands, j: $0.j) }, 2 * w + ecartGrands, PixelArt.EH)
    }()

    /// Dessine des pixels arrondis dans le contexte AppKit courant (origine en haut à gauche), centrés sur `centre`.
    private static func dessiner(_ paire: (cases: [Pixel], largeur: Int, hauteur: Int),
                                 centre: CGPoint, cellule: CGFloat, couleur: NSColor) {
        let cote = cellule * PixelArt.remplissage
        let rayon = cote * PixelArt.arrondi
        let x0 = centre.x - cellule * CGFloat(paire.largeur) / 2
        let y0 = centre.y - cellule * CGFloat(paire.hauteur) / 2
        couleur.setFill()
        for p in paire.cases {
            NSBezierPath(roundedRect: NSRect(x: x0 + CGFloat(p.i) * cellule, y: y0 + CGFloat(p.j) * cellule,
                                             width: cote, height: cote), xRadius: rayon, yRadius: rayon).fill()
        }
    }

    /// Icône de la barre des menus : deux petits yeux en gabarit (macOS l'adapte au thème clair ou sombre).
    static func barre() -> NSImage {
        let taille = NSSize(width: 26, height: 18)
        let image = NSImage(size: taille, flipped: true) { _ in
            dessiner(paireMini, centre: CGPoint(x: taille.width / 2, y: taille.height / 2), cellule: 1.8, couleur: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Icône de l'app, carrée, à la taille demandée (en pixels réels).
    static func icone(taille: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: taille, pixelsHigh: taille,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = NSSize(width: taille, height: taille)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        // Repère avec l'origine en haut à gauche, comme la grille de pixels.
        ctx.cgContext.translateBy(x: 0, y: CGFloat(taille))
        ctx.cgContext.scaleBy(x: 1, y: -1)

        let s = CGFloat(taille)
        // Gabarit des icônes macOS : carré arrondi de 824/1024 centré, rayon ≈ 22,5 %.
        let marge = s * 100 / 1024
        let carre = NSRect(x: marge, y: marge, width: s - 2 * marge, height: s - 2 * marge)
        let forme = NSBezierPath(roundedRect: carre, xRadius: carre.width * 0.225, yRadius: carre.width * 0.225)
        NSGradient(starting: ciel, ending: cielFonce)?.draw(in: forme, angle: -90)

        // Petites tailles : les petits yeux, plus lisibles. Sinon les yeux du bureau.
        let paire = taille <= 64 ? paireMini : paireGrande
        let cellule = carre.width * 0.72 / CGFloat(paire.largeur)
        dessiner(paire, centre: CGPoint(x: carre.midX, y: carre.midY), cellule: cellule, couleur: encre)
        return rep
    }

    /// Écrit le dossier AppIcon.iconset (toutes les tailles demandées par macOS).
    static func genererIconset(_ dossier: URL) throws {
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for echelle in [1, 2] {
                let nom = "icon_\(base)x\(base)" + (echelle == 2 ? "@2x" : "") + ".png"
                guard let png = icone(taille: base * echelle)?.representation(using: .png, properties: [:]) else { continue }
                try png.write(to: dossier.appendingPathComponent(nom))
            }
        }
    }
}

/// Logo de l'en-tête du menu : les deux petits yeux sur le carré bleu ciel de l'icône.
struct LogoOeil: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Color(nsColor: Icones.ciel), Color(nsColor: Icones.cielFonce)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
            Canvas { ctx, taille in
                let paire = Icones.paireMini
                let cellule: CGFloat = 2.0
                let cote = cellule * PixelArt.remplissage
                let x0 = (taille.width - cellule * CGFloat(paire.largeur)) / 2
                let y0 = (taille.height - cellule * CGFloat(paire.hauteur)) / 2
                for p in paire.cases {
                    let r = CGRect(x: x0 + CGFloat(p.i) * cellule, y: y0 + CGFloat(p.j) * cellule, width: cote, height: cote)
                    ctx.fill(Path(roundedRect: r, cornerRadius: cote * PixelArt.arrondi), with: .color(Color(white: 0.067)))
                }
            }
        }
        .frame(width: 36, height: 36)
    }
}
