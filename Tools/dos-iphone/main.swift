import Foundation
import SwiftData

func option(_ name: String) -> UInt64? {
    guard let at = CommandLine.arguments.firstIndex(of: name), at + 1 < CommandLine.arguments.count else { return nil }
    return UInt64(CommandLine.arguments[at + 1])
}

@MainActor
func main() throws {
    let isAlone = CommandLine.arguments.contains("--uno")
    let containers = try (0..<(isAlone ? 1 : 2)).map { _ in
        try ModelContainer(for: Expense.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }
    func fails(_ seed: UInt64, _ steps: [Step], tells: Bool = false) throws -> Failure? {
        try Story(seed: seed, containers: containers, tells: tells).run(steps)
    }
    let length = option("--cortas").map(Int.init)
    func steps(_ seed: UInt64) -> [Step] {
        length.map { Story.short(seed, length: $0, isAlone: isAlone) } ?? Story.steps(seed: seed, isAlone: isAlone)
    }
    if let seed = option("--semilla") {
        var steps = steps(seed)
        guard let first = try fails(seed, steps) else { return print("La \(seed) sale bien.") }
        // Quita pasos mientras siga fallando de lo mismo.
        var shrank = true
        while shrank {
            shrank = false
            for index in steps.indices.reversed() where index < steps.count {
                var fewer = steps
                fewer.remove(at: index)
                if try fails(seed, fewer)?.what == first.what { (steps, shrank) = (fewer, true) }
            }
        }
        let last = try fails(seed, steps, tells: true)
        print("\n\(last?.what ?? ""): \(last?.detail ?? "")")
        exit(1)
    }
    // Repartidas entre procesos: cada uno lleva las suyas.
    let from = option("--desde") ?? (length == nil ? 1 : 0)
    let total = option("--historias") ?? length.map { Story.shortCount(length: $0, isAlone: isAlone) } ?? 4_000
    guard let part = option("--parte") else { return try split(from: from, total: total) }
    let parts = option("--partes") ?? 1
    for seed in from..<(from + total) where seed % parts == part {
        let story = try Story(seed: seed, containers: containers, tells: false), failure = try story.run(steps(seed))
        if story.clashes > 0 { print("choca\t\(seed)\t") }
        if let failure { print("\(failure.what)\t\(seed)\t\(failure.detail)") }
    }
}

@MainActor
func split(from: UInt64, total: UInt64) throws {
    let start = Date(), parts = Int(option("--procesos") ?? 4)
    let running = try (0..<parts).map { part in
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        process.arguments = ["--parte", "\(part)", "--partes", "\(parts)", "--desde", "\(from)", "--historias", "\(total)"]
            + (option("--cortas").map { ["--cortas", "\($0)"] } ?? [])
            + CommandLine.arguments.filter { ["--sin-apartado", "--restaurar-como-antes", "--uno", "--zonas", "--con-454", "--cambia"].contains($0) }
        process.standardOutput = pipe
        try process.run()
        return (process, pipe)
    }
    var found: [String: [(seed: Int, detail: String)]] = [:]
    var broke = false
    for (process, pipe) in running {
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus != 0 { broke = true }
        for line in text.split(separator: "\n") {
            let one = line.split(separator: "\t", omittingEmptySubsequences: false)
            if one.count == 3, let seed = Int(one[1]) { found[String(one[0]), default: []].append((seed, String(one[2]))) }
        }
    }
    let clashed = found.removeValue(forKey: "choca")?.count ?? 0
    let apart = found.filter { $0.key.hasPrefix("aparte") }.values.map(\.count).reduce(0, +)
    let bad = found.values.map(\.count).reduce(0, +) - apart
    print("dos-iphone: \(total) historias\(CommandLine.arguments.contains("--uno") ? " de un solo iPhone" : "") en \(Int(Date().timeIntervalSince(start))) s, \(clashed) con choque, \(bad) mal, \(apart) aparte")
    for (what, all) in found.sorted(by: { $0.value.count > $1.value.count }) {
        let few = all.sorted { $0.seed < $1.seed }.prefix(4).map { "\($0.seed)" }.joined(separator: ", ")
        print("  \(what): \(all.count) (semillas \(few))")
    }
    if broke { print("dos-iphone: un proceso se cayó") }
    exit(bad == 0 && !broke ? 0 : 1)
}

try MainActor.assumeIsolated { try main() }
