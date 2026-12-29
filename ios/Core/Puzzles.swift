import Foundation

/// The same day always gives the same puzzles.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum PuzzleDay {
    static func number(_ date: Date = Date()) -> Int {
        let calendar = Dates.london
        let first = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? date
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: date)).day ?? 0
    }
}

struct Sudoku {
    let clues: [Int]
    let solution: [Int]

    init(day: Int) {
        var random = SeededRandom(day &* 31 &+ 7)
        var full = [Int](repeating: 0, count: 81)
        _ = Sudoku.fill(&full, &random)
        var grid = full
        var left = 81
        for cell in Array(0..<81).shuffled(using: &random) where left > 34 {
            let kept = grid[cell]
            grid[cell] = 0
            var copy = grid
            if Sudoku.count(&copy, limit: 2) == 1 { left -= 1 } else { grid[cell] = kept }
        }
        clues = grid
        solution = full
    }

    static func options(_ grid: [Int], _ cell: Int) -> [Int] {
        var used = 0
        let row = cell / 9, column = cell % 9
        let top = row / 3 * 3, side = column / 3 * 3
        for i in 0..<9 {
            used |= 1 << grid[row * 9 + i]
            used |= 1 << grid[i * 9 + column]
            used |= 1 << grid[(top + i / 3) * 9 + side + i % 3]
        }
        return (1...9).filter { used & (1 << $0) == 0 }
    }

    /// The empty square with the fewest choices, which keeps the search short.
    private static func tightest(_ grid: [Int]) -> (Int, [Int])? {
        var best: (Int, [Int])?
        for cell in 0..<81 where grid[cell] == 0 {
            let choices = options(grid, cell)
            if choices.count < (best?.1.count ?? 10) { best = (cell, choices) }
            if choices.count <= 1 { break }
        }
        return best
    }

    private static func fill(_ grid: inout [Int], _ random: inout SeededRandom) -> Bool {
        guard let (cell, choices) = tightest(grid) else { return true }
        for value in choices.shuffled(using: &random) {
            grid[cell] = value
            if fill(&grid, &random) { return true }
        }
        grid[cell] = 0
        return false
    }

    static func count(_ grid: inout [Int], limit: Int) -> Int {
        guard let (cell, choices) = tightest(grid) else { return 1 }
        var found = 0
        for value in choices {
            grid[cell] = value
            found += count(&grid, limit: limit - found)
            if found >= limit { break }
        }
        grid[cell] = 0
        return found
    }
}

struct WordSearch {
    static let size = 10
    static let bank = ["TRAM", "CASTLE", "TRENT", "LACE", "CAVES", "GOOSE", "MARKET", "HOCKLEY", "CANAL", "BRIDGE", "THEATRE", "SHERWOOD",
                       "LIONS", "SQUARE", "ARCHER", "WINDMILL", "RIVER", "CRICKET", "ARENA", "LENTON", "WOLLATON", "BEESTON", "CLIFTON", "ARNOLD"]
    let letters: [Character]
    let words: [String]
    let places: [String: [Int]]

    init(day: Int) {
        var random = SeededRandom(day &* 17 &+ 3)
        let size = WordSearch.size
        var grid = [Character?](repeating: nil, count: size * size)
        var placed: [String: [Int]] = [:]
        for word in WordSearch.bank.shuffled(using: &random) where placed.count < 7 {
            for _ in 0..<120 {
                let (dx, dy) = [(1, 0), (0, 1), (1, 1), (1, -1)].randomElement(using: &random) ?? (1, 0)
                let x = Int.random(in: 0..<size, using: &random), y = Int.random(in: 0..<size, using: &random)
                let endX = x + dx * (word.count - 1), endY = y + dy * (word.count - 1)
                guard (0..<size).contains(endX), (0..<size).contains(endY) else { continue }
                let cells = (0..<word.count).map { (y + dy * $0) * size + x + dx * $0 }
                guard zip(cells, word).allSatisfy({ grid[$0] == nil || grid[$0] == $1 }) else { continue }
                for (cell, letter) in zip(cells, word) { grid[cell] = letter }
                placed[word] = cells
                break
            }
        }
        let alphabet = Array("ABCDEFGHIJKLMNOPRSTUVWY")
        letters = grid.map { $0 ?? alphabet.randomElement(using: &random) ?? "E" }
        words = placed.keys.sorted()
        places = placed
    }

    /// Finds the word between two tapped letters, in either direction.
    func word(from a: Int, to b: Int) -> String? {
        places.first { _, cells in
            guard let first = cells.first, let last = cells.last else { return false }
            return (first, last) == (a, b) || (first, last) == (b, a)
        }?.key
    }
}

struct Scramble {
    struct Clue: Hashable { let answer: String; let mixed: String; let hint: String }
    static let bank: [(String, String)] = [
        ("BEESTON", "West of the city, on the tram line"), ("ARNOLD", "North of Mapperley"), ("CLIFTON", "South of the river, at the end of a tram line"),
        ("HUCKNALL", "Northern end of the tram"), ("BULWELL", "Has a tram stop and a market place"), ("RADFORD", "Just west of the centre"),
        ("SNEINTON", "Home of a working windmill"), ("WOLLATON", "Known for its hall and deer"), ("HOCKLEY", "Independent shops and bars"),
        ("CARLTON", "East of the city"), ("LENTON", "Near the university"), ("BASFORD", "Between Hyson Green and Bulwell"),
        ("MAPPERLEY", "Up on the hill, with a long high street"), ("STAPLEFORD", "Out towards Derbyshire"), ("MANSFIELD", "Market town to the north"),
        ("NEWARK", "Castle on the Trent"), ("GEDLING", "Has a country park on an old colliery")
    ]
    let clues: [Clue]

    init(day: Int) {
        var random = SeededRandom(day &* 13 &+ 11)
        var made: [Clue] = []
        for (answer, hint) in Scramble.bank.shuffled(using: &random).prefix(5) {
            var mixed = answer
            while mixed == answer { mixed = String(answer.shuffled(using: &random)) }
            made.append(Clue(answer: answer, mixed: mixed, hint: hint))
        }
        clues = made
    }

    static func isRight(_ guess: String, _ clue: Clue) -> Bool {
        guess.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == clue.answer
    }
}
