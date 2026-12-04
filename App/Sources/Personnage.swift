import AppKit
import SwiftUI

enum EtatVisage: Equatable { case normal, cligne, dort, heureuse, soupire, siffle }
enum Bouche: Equatable { case trait, sourire, moue }

/// Tout ce qu'il faut pour dessiner le visage à un instant donné.
struct Visage: Equatable {
    var etat: EtatVisage = .normal
    var bouche: Bouche = .trait
    var avecBouche = true
    var avecSourcils = true        // sourcils expressifs (suivent l'humeur)
    var regard: CGPoint = .zero    // direction de la souris, de -1 à 1 : seule la pupille bouge
    var fermeture: Double = 0      // paupières : 0 ouvert → 1 fermé (suit l'angle de l'écran)
    var phase: Double = 0          // avance des animations (zZ, notes)
    var couleurFond = Color(hex: "#BFE0F5")
    var couleurEncre: Color? = nil   // nil = noir sur fond clair, blanc sur fond foncé
}

/// Le visage en pixel art : gros pixels noirs seulement (le blanc de l'œil est le fond),
/// œil de 9 × 11 pixels, pupille de 3 × 3, pixels aux coins arrondis séparés par un petit espace.
enum PixelArt {
    enum Teinte { case encre, papier }
    struct Case: Equatable { let i: Int; let j: Int; let t: Teinte }

    // Proportions d'un pixel (maquette : 18 px, coins de 4 px, espace de 3 px → case de 21 px).
    static let remplissage: CGFloat = 18.0 / 21.0
    static let arrondi: CGFloat = 4.0 / 18.0

    // MARK: Un œil

    static let EW = 9, EH = 11
    private static let cx = Double(EW) / 2, cy = Double(EH) / 2

    /// Le contour de l'œil, dessiné à la main dans Figma (composant « Œil », état Ouvert, sans la pupille).
    static let gabarit: [[Bool]] = [
        "...###...",
        "..#...#..",
        ".#.....#.",
        "#.......#",
        "#.......#",
        "#.......#",
        "#.......#",
        "#.......#",
        ".#.....#.",
        "..#...#..",
        "...###...",
    ].map { $0.map { $0 == "#" } }

    static func contour(_ i: Int, _ j: Int) -> Bool {
        i >= 0 && j >= 0 && i < EW && j < EH && gabarit[j][i]
    }
    /// Dans l'œil : entre le premier et le dernier pixel du contour de la rangée.
    static func dedans(_ i: Int, _ j: Int) -> Bool {
        guard i >= 0, j >= 0, i < EW, j < EH,
              let a = gabarit[j].firstIndex(of: true), let b = gabarit[j].lastIndex(of: true) else { return false }
        return i >= a && i <= b
    }
    /// Une case où la pupille peut aller : dans le blanc, avec un pixel blanc entre elle et le contour.
    private static func libre(_ i: Int, _ j: Int) -> Bool {
        dedans(i, j) && !contour(i, j) && !contour(i - 1, j) && !contour(i + 1, j) && !contour(i, j - 1) && !contour(i, j + 1)
    }

    /// Les cases de la pupille (3 × 3) décalée de (dx, dy), ou nil si elle ne tient pas.
    private static func pupille(_ dx: Int, _ dy: Int) -> [(Int, Int)]? {
        let i0 = 3 + dx, j0 = 4 + dy  // 3 et 4 : pupille centrée dans 9 × 11
        var cases: [(Int, Int)] = []
        for a in 0..<3 { for b in 0..<3 {
            guard libre(i0 + a, j0 + b) else { return nil }
            cases.append((i0 + a, j0 + b))
        } }
        return cases
    }
    /// Tous les décalages possibles de la pupille, calculés une fois.
    private static let decalages: [(Int, Int)] = (-2...2).flatMap { dx in (-3...3).compactMap { dy in
        pupille(dx, dy) == nil ? nil : (dx, dy) } }

    /// Le décalage possible le plus proche de la direction voulue (regard de -1 à 1).
    static func decalage(vers regard: CGPoint) -> (Int, Int) {
        let cible = (Double(regard.x) * 1.5, Double(regard.y) * 2.5)
        return decalages.min { a, b in
            hypot(Double(a.0) - cible.0, Double(a.1) - cible.1) < hypot(Double(b.0) - cible.0, Double(b.1) - cible.1)
        } ?? (0, 0)
    }

    enum ModeOeil { case ouvert, ferme, ravi }

    /// Un œil : contour et pupille, en noir seulement ; `paupiere` = rangée où tombe la paupière.
    static func oeil(dx: Int = 0, dy: Int = 0, paupiere: Int? = nil, mode: ModeOeil = .ouvert) -> [Case] {
        func u(_ i: Int) -> Double { (Double(i) + 0.5 - cx) / cx }
        switch mode {
        case .ferme:  // une courbe vers le bas
            return (1..<(EW - 1)).map { Case(i: $0, j: Int((cy + 1.6 * (1 - u($0) * u($0))).rounded()), t: .encre) }
        case .ravi:   // un « ^ » (dessiné dans Figma)
            return ((2...6).map { Case(i: $0, j: 4, t: .encre) }) + [Case(i: 1, j: 5, t: .encre), Case(i: 7, j: 5, t: .encre)]
        case .ouvert: break
        }
        var noirs = Set<Int>()
        func cle(_ i: Int, _ j: Int) -> Int { j * 100 + i }
        for i in 0..<EW { for j in 0..<EH where contour(i, j) { noirs.insert(cle(i, j)) } }
        for (i, j) in pupille(dx, dy) ?? pupille(0, 0)! { noirs.insert(cle(i, j)) }
        if let lid = paupiere {  // tout ce qui est au-dessus disparaît, la rangée de la paupière devient une ligne
            noirs = noirs.filter { $0 / 100 > lid }
            for i in 0..<EW where dedans(i, lid) { noirs.insert(cle(i, lid)) }
        }
        return noirs.map { Case(i: $0 % 100, j: $0 / 100, t: .encre) }
    }

    // MARK: Sourcils, bouche, petits dessins

    enum Humeur { case neutre, triste, joyeuse, detendue }

    static func sourcil(_ humeur: Humeur, gauche: Bool) -> [Case] {
        (1..<(EW - 1)).map { i in
            let u = (Double(i) + 0.5 - cx) / cx
            let j: Double
            switch humeur {
            case .neutre: j = 1.4 - 1.2 * (1 - u * u)
            case .joyeuse: j = 0.9 - 1.4 * (1 - u * u)
            case .detendue: j = 2
            case .triste:
                let t = gauche ? Double(i - 1) / Double(EW - 3) : 1 - Double(i - 1) / Double(EW - 3)
                j = 2 - 2 * t  // côté intérieur (vers le nez) relevé
            }
            return Case(i: i, j: max(0, Int(j.rounded())), t: .encre)
        }
    }

    static let ecartYeux = 7
    static let largeur = EW * 2 + ecartYeux   // 25 colonnes
    static let hauteur = 4 + EH + 1 + 3       // 19 rangées
    private static let milieu = largeur / 2

    enum FormeBouche { case trait, sourire, moue, o }
    static func bouche(_ forme: FormeBouche) -> [Case] {
        let m = milieu
        func k(_ i: Int, _ j: Int) -> Case { Case(i: i, j: j, t: .encre) }
        switch forme {
        case .trait: return (m - 1...m + 1).map { k($0, 0) }
        case .sourire: return [k(m - 2, 0), k(m + 2, 0)] + (m - 1...m + 1).map { k($0, 1) }
        case .moue: return [k(m - 2, 1), k(m + 2, 1)] + (m - 1...m + 1).map { k($0, 0) }
        case .o: return [k(m, 0), k(m - 1, 1), k(m + 1, 1), k(m, 2)]
        }
    }

    /// Petit dessin à partir de lignes de texte (« # » = pixel).
    static func motif(_ lignes: [String], _ x: Int, _ y: Int) -> [Case] {
        lignes.enumerated().flatMap { j, ligne in
            ligne.enumerated().compactMap { i, c in c == "#" ? Case(i: x + i, j: y + j, t: .encre) : nil }
        }
    }
    static let petitZ = ["###", ".#.", "###"]
    static let grandZ = ["####", "..#.", ".#..", "####"]
    static let note = [".##", ".#.", ".#.", "##.", "##."]

    // MARK: Le visage complet

    static func visage(_ v: Visage) -> [Case] {
        var cases: [Case] = []
        func ajouter(_ c: [Case], _ ox: Int, _ oy: Int) { cases += c.map { Case(i: $0.i + ox, j: $0.j + oy, t: $0.t) } }

        // Yeux
        let o: [Case]
        switch v.etat {
        case .cligne, .dort: o = oeil(mode: .ferme)
        case .heureuse: o = oeil(mode: .ravi)
        case .soupire: o = oeil(dy: 1, paupiere: 3)
        case .normal, .siffle:
            let (dx, dy) = decalage(vers: v.regard)
            if v.fermeture > 0.92 { o = oeil(mode: .ferme) }
            else if v.fermeture > 0.04 { o = oeil(dx: dx, dy: dy, paupiere: max(1, Int((v.fermeture * 8).rounded()))) }
            else { o = oeil(dx: dx, dy: dy) }
        }
        ajouter(o, 0, 4)
        ajouter(o, EW + ecartYeux, 4)

        // Sourcils
        if v.avecSourcils {
            let humeur: Humeur
            switch v.etat {
            case .heureuse, .siffle: humeur = .joyeuse
            case .soupire: humeur = .triste
            case .dort: humeur = .detendue
            default: humeur = v.bouche == .moue ? .triste : (v.bouche == .sourire ? .joyeuse : .neutre)
            }
            ajouter(sourcil(humeur, gauche: true), 0, 0)
            ajouter(sourcil(humeur, gauche: false), EW + ecartYeux, 0)
        }

        // Bouche
        if v.avecBouche {
            let forme: FormeBouche
            switch v.etat {
            case .heureuse: forme = .sourire
            case .soupire, .siffle: forme = .o
            default: forme = v.bouche == .sourire ? .sourire : (v.bouche == .moue ? .moue : .trait)
            }
            ajouter(bouche(forme), 0, 4 + EH + 1)
        }

        // zZ qui montent quand elle dort, notes quand elle siffle
        let monte = Int((v.phase.truncatingRemainder(dividingBy: 2) / 2 * 4).rounded(.down))
        if v.etat == .dort {
            cases += motif(petitZ, largeur - 4, -4 - monte)
            cases += motif(grandZ, largeur - 1, -9 - monte)
        }
        if v.etat == .siffle {
            cases += motif(note, largeur - 4, -6 - monte)
            cases += motif(note, largeur, -10 - monte)
        }
        return cases
    }
}

/// Dessin du visage sur le bureau.
enum Dessin {
    /// Couleurs selon le fond : noir sur fond clair, blanc sur fond sombre.
    struct Palette {
        var encre: Color, papier: Color
        init(fond: Color, encre imposee: Color? = nil) {
            if fond.estSombre { encre = .white; papier = fond } else { encre = Color(white: 0.067); papier = .white }
            if let imposee { encre = imposee }
        }
        func couleur(_ t: PixelArt.Teinte) -> Color { t == .encre ? encre : papier }
    }

    /// Dessine le visage centré sur `centre`, large de `largeur` points (35 pixels).
    static func yeux(_ ctx: GraphicsContext, centre: CGPoint, largeur: CGFloat, v: Visage) {
        let pal = Palette(fond: v.couleurFond, encre: v.couleurEncre)
        let cellule = (largeur / CGFloat(PixelArt.largeur)).rounded()
        let cote = (cellule * PixelArt.remplissage).rounded()
        let rayon = cote * PixelArt.arrondi
        let ox = (centre.x - cellule * CGFloat(PixelArt.largeur) / 2).rounded()
        // Descendu de 3 gros pixels : de la place au-dessus pour les zZ et les notes.
        let oy = (centre.y - cellule * CGFloat(PixelArt.hauteur) / 2 + 3 * cellule).rounded()
        for c in PixelArt.visage(v) {
            let r = CGRect(x: ox + CGFloat(c.i) * cellule, y: oy + CGFloat(c.j) * cellule, width: cote, height: cote)
            ctx.fill(Path(roundedRect: r, cornerRadius: rayon), with: .color(pal.couleur(c.t)))
        }
    }
}
