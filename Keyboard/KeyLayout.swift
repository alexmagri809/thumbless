import CoreGraphics

enum KeyboardPage {
    case letters, numbers, symbols
}

enum KeyKind: Equatable {
    case char(String)
    case shift, delete, space, returnKey, mic, globe
    case page(KeyboardPage)   // "123", "ABC", "#+="
}

struct KeySlot {
    let kind: KeyKind
    let frame: CGRect
}

/// Measured from Apple's English keyboard on iOS 27.
struct KeyMetrics: Equatable {
    var rowHeight: CGFloat
    var rowGap: CGFloat
    var topInset: CGFloat
    var bottomInset: CGFloat
    var sideInset: CGFloat = 6.5
    var keyGap: CGFloat = 6
    var cornerRadius: CGFloat = 8.5
    var letterSize: CGFloat = 22
    var letterLift: CGFloat = 1.5   // how far above the middle of the key capitals sit
    var spaceColumn: CGFloat = 1    // where the space bar starts, counted in z x c v b n m columns

    // iOS 27 ends other keyboards 17 pt above the end of Apple's, so upright the last row sits right at the bottom.
    // With the 44 pt bar that starts the keyboard where Apple's starts, and the keys 4 pt higher.
    static let portrait = KeyMetrics(rowHeight: 43, rowGap: 11, topInset: 4, bottomInset: 0)
    static let large = KeyMetrics(rowHeight: 45, rowGap: 11, topInset: 8, bottomInset: 7)   // Pro Max
    static let duo = KeyMetrics(rowHeight: 45, rowGap: 11, topInset: 0, bottomInset: 5, letterSize: 24)
    static let landscape = KeyMetrics(rowHeight: 32, rowGap: 8, topInset: 7, bottomInset: 2, sideInset: 8, cornerRadius: 7.5,
                                      letterSize: 19, letterLift: 0, spaceColumn: 0.5)

    static func stock(width: CGFloat, compact: Bool) -> KeyMetrics {
        compact ? landscape : width < 410 ? portrait : width < 445 ? large : duo
    }

    var keysHeight: CGFloat { topInset + rowHeight * 4 + rowGap * 3 + bottomInset }

    /// Shrinks the rows when iOS gives the keyboard less height than it asked for, so the bottom row is never cut off.
    func fitted(to height: CGFloat) -> KeyMetrics {
        guard height > 0, height < keysHeight else { return self }
        let k = height / keysHeight
        var m = self
        m.rowHeight *= k; m.rowGap *= k; m.topInset *= k; m.bottomInset *= k
        return m
    }
}

enum KeyLayout {
    static let letters = [["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                          ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
                          ["z", "x", "c", "v", "b", "n", "m"]]
    static let numbers = [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                          ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
                          [".", ",", "?", "!", "'"]]
    static let symbols = [["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
                          ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
                          [".", ",", "?", "!", "'"]]

    /// The stock English layout. The mic sits right of space, where the iPhone Duo's own keyboard has it.
    static func slots(page: KeyboardPage, width W: CGFloat, metrics m: KeyMetrics, showGlobe: Bool) -> [KeySlot] {
        let rows = page == .letters ? letters : page == .numbers ? numbers : symbols
        let unit = (W - 2 * m.sideInset - 9 * m.keyGap) / 10
        let special = unit * 1.36
        var out: [KeySlot] = []

        func y(_ row: Int) -> CGFloat { m.topInset + CGFloat(row) * (m.rowHeight + m.rowGap) }
        func rect(_ x: CGFloat, _ row: Int, _ w: CGFloat) -> CGRect { CGRect(x: x, y: y(row), width: w, height: m.rowHeight) }
        func place(_ keys: [String], row: Int, x0: CGFloat, w: CGFloat) {
            for (i, k) in keys.enumerated() {
                out.append(KeySlot(kind: .char(k), frame: rect(x0 + CGFloat(i) * (w + m.keyGap), row, w)))
            }
        }
        func span(_ n: Int, _ w: CGFloat) -> CGFloat { CGFloat(n) * w + CGFloat(n - 1) * m.keyGap }

        place(rows[0], row: 0, x0: m.sideInset, w: unit)
        place(rows[1], row: 1, x0: (W - span(rows[1].count, unit)) / 2, w: unit)

        let left: KeyKind = page == .letters ? .shift : .page(page == .numbers ? .symbols : .numbers)
        out.append(KeySlot(kind: left, frame: rect(m.sideInset, 2, special)))
        if page == .letters {
            place(rows[2], row: 2, x0: (W - span(7, unit)) / 2, w: unit)
        } else {
            let gap = (unit * 0.5).rounded()   // stock leaves extra room beside #+= and delete
            let region = W - 2 * m.sideInset - 2 * special - 2 * gap
            let w = (region - 4 * m.keyGap) / 5
            place(rows[2], row: 2, x0: m.sideInset + special + gap, w: w)
        }
        out.append(KeySlot(kind: .delete, frame: rect(W - m.sideInset - special, 2, special)))

        // The bottom row lines up with the z x c v b n m columns.
        let z = (W - span(7, unit)) / 2
        func column(_ i: CGFloat) -> CGFloat { z + i * (unit + m.keyGap) }
        let space = showGlobe ? 1 : m.spaceColumn
        func key(_ kind: KeyKind, from: CGFloat, to: CGFloat) { out.append(KeySlot(kind: kind, frame: rect(from, 3, to - from))) }
        key(.page(page == .letters ? .numbers : .letters), from: m.sideInset, to: column(showGlobe ? 0 : space) - m.keyGap)
        if showGlobe { key(.globe, from: column(0), to: column(1) - m.keyGap) }
        key(.space, from: column(space), to: column(6) - m.keyGap)
        key(.mic, from: column(6), to: column(7) - m.keyGap)
        key(.returnKey, from: column(7), to: W - m.sideInset)
        return out
    }
}

/// Long-press accents and alternates, as on the stock keyboard.
enum Alternates {
    static let map: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"], "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["î", "ï", "í", "ī", "į", "ì"], "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "u": ["û", "ü", "ù", "ú", "ū"], "c": ["ç", "ć", "č"], "n": ["ñ", "ń"], "s": ["ß", "ś", "š"],
        "y": ["ÿ"], "z": ["ž", "ź", "ż"], "l": ["ł"],
        "0": ["°"], "-": ["–", "—", "•"], "/": ["\\"], "$": ["₽", "¥", "€", "¢", "£", "₩"], "&": ["§"],
        "\"": ["„", "“", "”", "«", "»"], ".": ["…"], "?": ["¿"], "!": ["¡"], "'": ["’", "‘", "`"], "%": ["‰"],
    ]
}
