import SwiftUI

struct PuzzlesView: View {
    @AppStorage("solved") private var solved = ""
    private let day = PuzzleDay.number()

    private func done(_ name: String) -> Bool { solved.split(separator: ",").contains("\(name)-\(day)") }
    private func finish(_ name: String) {
        guard !done(name) else { return }
        solved = (solved.split(separator: ",").suffix(60).map(String.init) + ["\(name)-\(day)"]).joined(separator: ",")
    }

    /// Days in a row with at least one puzzle finished, counting today or yesterday as the latest.
    private var streak: Int {
        let days = Set(solved.split(separator: ",").compactMap { Int($0.split(separator: "-").last ?? "") })
        var at = days.contains(day) ? day : day - 1, count = 0
        while days.contains(at) { count += 1; at -= 1 }
        return count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(streak == 0 ? "Three new ones every day" : streak == 1 ? "1 day in a row. Keep it going." : "\(streak) days in a row")
                        .font(.headline).foregroundColor(Theme.soft).padding(.horizontal, 8).padding(.bottom, 6)
                    tile("Number grid", "Fill every row, column and box with 1 to 9", "square.grid.3x3.fill", "sudoku", 0x2438C9, .white) { SudokuView(day: day) { finish("sudoku") } }
                    tile("Word hunt", "Find the Nottingham words in the letters", "text.magnifyingglass", "words", 0xFFC93C, Theme.hex(0x3B2A00)) { WordHuntView(day: day) { finish("words") } }
                    tile("Mixed-up places", "Unscramble five local place names", "shuffle", "places", 0xC42A60, .white) { PlacesView(day: day) { finish("places") } }
                }
                .padding(12)
            }
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle("Puzzles")
        }
    }

    private func tile<Destination: View>(_ title: String, _ detail: String, _ icon: String, _ key: String, _ fill: UInt32, _ ink: Color,
                                         @ViewBuilder _ destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination().navigationTitle(title).navigationBarTitleDisplayMode(.inline) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(Theme.headline(.title2))
                    Text(done(key) ? "Finished today" : detail).font(.subheadline)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                Image(systemName: done(key) ? "checkmark" : icon).font(.system(size: 44, weight: .bold)).opacity(0.9).accessibilityHidden(true)
            }
            .foregroundColor(ink).padding(24)
            .frame(maxWidth: .infinity, minHeight: 144)
            .background { ZStack { Theme.hex(fill); Paving() } }
            .clipShape(Slab(cut: 26)).contentShape(Slab(cut: 26))
        }
        .buttonStyle(Press())
    }
}

struct SudokuView: View {
    let day: Int
    let finished: () -> Void
    @State private var puzzle: Sudoku?
    @State private var values: [Int] = []
    @State private var selected: Int?
    @State private var showWrong = false

    private var key: String { "sudoku-\(day)" }
    private var solved: Bool { puzzle.map { $0.solution == values } ?? false }

    var body: some View {
        ScrollView {
            if let puzzle, values.count == 81 {
                VStack(spacing: 20) {
                    grid(puzzle)
                    if solved { Text("Solved. A new grid arrives tomorrow.").font(.headline).foregroundColor(Theme.accent) }
                    HStack(spacing: 5) {
                        ForEach(1..<10) { number in
                            Button { enter(number, puzzle) } label: {
                                Text("\(number)").font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    HStack(spacing: 24) {
                        Button("Erase") { enter(0, puzzle) }
                        Button(showWrong ? "Hide mistakes" : "Show mistakes") { showWrong.toggle() }
                    }
                    .frame(minHeight: 44)
                }
                .padding(20)
            } else { ProgressView("Setting today's grid").padding(80) }
        }
        .background(Theme.page)
        .task {
            guard puzzle == nil else { return }
            let today = day
            let made = await Task.detached(priority: .userInitiated) { Sudoku(day: today) }.value
            let old = UserDefaults.standard.array(forKey: key) as? [Int]
            values = old?.count == 81 ? old! : made.clues
            puzzle = made
        }
    }

    private func enter(_ number: Int, _ puzzle: Sudoku) {
        guard let selected, puzzle.clues[selected] == 0, !solved else { return }
        values[selected] = number
        UserDefaults.standard.set(values, forKey: key)
        if values == puzzle.solution {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            finished()
        }
    }

    private func grid(_ puzzle: Sudoku) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<9, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<9, id: \.self) { column in cell(row * 9 + column, puzzle) }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            GeometryReader { box in
                Path { path in
                    for i in 0...3 {
                        let at = box.size.width * CGFloat(i) / 3
                        path.move(to: CGPoint(x: at, y: 0)); path.addLine(to: CGPoint(x: at, y: box.size.height))
                        path.move(to: CGPoint(x: 0, y: at)); path.addLine(to: CGPoint(x: box.size.width, y: at))
                    }
                }.stroke(Theme.accent, lineWidth: 2)
            }.allowsHitTesting(false)
        }
    }

    private func cell(_ index: Int, _ puzzle: Sudoku) -> some View {
        let given = puzzle.clues[index] != 0
        let value = values[index]
        let wrong = showWrong && !given && value != 0 && value != puzzle.solution[index]
        return Button { selected = index } label: {
            Text(value == 0 ? " " : "\(value)")
                .font(.system(.title3, design: .rounded).weight(given ? .bold : .regular))
                .foregroundColor(wrong ? .red : given ? Theme.ink : Theme.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected == index ? Theme.gold.opacity(0.45) : given ? Theme.card : Theme.page)
                .border(Theme.soft.opacity(0.25), width: 0.5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Row \(index / 9 + 1), column \(index % 9 + 1), \(value == 0 ? "empty" : String(value))")
    }
}

struct WordHuntView: View {
    let day: Int
    let finished: () -> Void
    @State private var found: Set<String> = []
    @State private var first: Int?
    private let puzzle: WordSearch

    init(day: Int, finished: @escaping () -> Void) {
        self.day = day
        self.finished = finished
        puzzle = WordSearch(day: day)
    }

    var body: some View {
        let lit = Set(found.flatMap { puzzle.places[$0] ?? [] })
        ScrollView {
            VStack(spacing: 20) {
                Text(found.count == puzzle.words.count ? "All found. More tomorrow." : first == nil ? "Tap the first letter of a word" : "Now tap its last letter")
                    .font(.headline).foregroundColor(Theme.accent)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: WordSearch.size), spacing: 2) {
                    ForEach(0..<puzzle.letters.count, id: \.self) { index in
                        Button { tap(index) } label: {
                            Text(String(puzzle.letters[index])).font(.system(.title3, design: .rounded).weight(.semibold))
                                .foregroundColor(Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(first == index ? Theme.gold : lit.contains(index) ? Theme.gold.opacity(0.45) : Theme.card)
                        }
                        .buttonStyle(.plain)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 10) {
                    ForEach(puzzle.words, id: \.self) { word in
                        Text(word.capitalized).strikethrough(found.contains(word)).foregroundColor(found.contains(word) ? Theme.soft : Theme.ink)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.page)
        .onAppear { found = Set(UserDefaults.standard.stringArray(forKey: "words-\(day)") ?? []) }
    }

    private func tap(_ index: Int) {
        guard let start = first else { first = index; return }
        first = nil
        guard let word = puzzle.word(from: start, to: index), !found.contains(word) else { return }
        found.insert(word)
        UserDefaults.standard.set(Array(found), forKey: "words-\(day)")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if found.count == puzzle.words.count { finished() }
    }
}

struct PlacesView: View {
    let day: Int
    let finished: () -> Void
    @State private var guesses: [String: String] = [:]
    private let puzzle: Scramble

    init(day: Int, finished: @escaping () -> Void) {
        self.day = day
        self.finished = finished
        puzzle = Scramble(day: day)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(puzzle.clues, id: \.answer) { clue in
                    let right = Scramble.isRight(guesses[clue.answer] ?? "", clue)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(clue.mixed).font(.system(.title2, design: .rounded).weight(.semibold)).tracking(4).foregroundColor(Theme.ink)
                        Text(clue.hint).font(.subheadline).foregroundColor(Theme.soft)
                        HStack {
                            TextField("Your answer", text: Binding(get: { guesses[clue.answer] ?? "" }, set: { update(clue, $0) }))
                                .textInputAutocapitalization(.characters).autocorrectionDisabled().disabled(right)
                            if right { Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.accent).accessibilityLabel("Correct") }
                        }
                        .padding(14).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.page)
        .onAppear { guesses = UserDefaults.standard.dictionary(forKey: "places-\(day)") as? [String: String] ?? [:] }
    }

    private func update(_ clue: Scramble.Clue, _ text: String) {
        guesses[clue.answer] = text
        UserDefaults.standard.set(guesses, forKey: "places-\(day)")
        if puzzle.clues.allSatisfy({ Scramble.isRight(guesses[$0.answer] ?? "", $0) }) { finished() }
    }
}
