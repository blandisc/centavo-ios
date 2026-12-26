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
    guard CommandLine.arguments.contains("--parte") else { return try split(from: from, total: total) }
    let limit = option("--tope") ?? 1_024, start = Date()
    var told = 0
    for seed in from..<(from + total) {
        // Lo que dejó una historia se suelta antes de la que sigue: sin esto se juntaba todo hasta el final, y seis
        // procesos trabaron la Mac con 89 GB (26 dic 2026).
        try autoreleasepool {
            let story = try Story(seed: seed, containers: containers, tells: false), failure = try story.run(steps(seed))
            if story.clashes > 0 { print("choca\t\(seed)\t") }
            if let failure { print("\(failure.what)\t\(seed)\t\(failure.detail)") }
        }
        let used = megabytes()
        if CommandLine.arguments.contains("--memoria"), Int(Date().timeIntervalSince(start)) / 30 > told {
            told += 1
            print("\(told * 30) s: \(used) MB, \(seed - from + 1) historias")
            fflush(stdout)
        }
        if used > limit {
            print("memoria\t\(seed)\t\(used)")
            fflush(stdout)
            exit(3)
        }
    }
    print("hechas\t\(total)\t")
}

/// Lo que ocupa este proceso, como lo cuenta el Monitor de Actividad.
func megabytes() -> UInt64 {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return result == KERN_SUCCESS ? info.phys_footprint / 1_048_576 : 0
}

/// Lo que va diciendo cada proceso.
final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private var stop = false
    var text: [String] { lock.withLock { lines } }
    var isStopped: Bool { lock.withLock { stop } }
    func add(_ text: String, failed: Bool) {
        lock.withLock {
            lines += text.split(separator: "\n").map(String.init)
            if failed { stop = true }
        }
    }
}

/// En tandas cortas: cada proceso hace unas cuantas, termina y suelta todo. Ninguno pasa de 1 GB, ni entre todos de 4;
/// si uno lo pasa o se cae, no empieza ninguna más y se dice que quedó incompleta.
@MainActor
func split(from: UInt64, total: UInt64) throws {
    let start = Date(), parts = max(1, Int(option("--procesos") ?? 4)), each: UInt64 = 500
    let limit = min(1_024, 4_096 / parts)
    let heard = Heard(), queue = OperationQueue()
    queue.maxConcurrentOperationCount = parts
    let options = (option("--cortas").map { ["--cortas", "\($0)"] } ?? [])
        + CommandLine.arguments.filter { ["--sin-apartado", "--restaurar-como-antes", "--uno", "--zonas", "--con-454", "--cambia", "--detiene", "--iguales"].contains($0) }
    for first in stride(from: from, to: from + total, by: UInt64.Stride(each)) {
        let count = min(each, from + total - first)
        queue.addOperation {
            guard !heard.isStopped else { return }
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = ["--parte", "--tope", "\(limit)", "--desde", "\(first)", "--historias", "\(count)"] + options
            process.standardOutput = pipe
            guard (try? process.run()) != nil else { return heard.add("", failed: true) }
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            heard.add(text, failed: process.terminationStatus != 0)
        }
    }
    queue.waitUntilAllOperationsAreFinished()
    var found: [String: [(seed: Int, detail: String)]] = [:]
    for line in heard.text {
        let one = line.split(separator: "\t", omittingEmptySubsequences: false)
        if one.count == 3, let seed = Int(one[1]) { found[String(one[0]), default: []].append((seed, String(one[2]))) }
    }
    let done = found.removeValue(forKey: "hechas")?.map(\.seed).reduce(0, +) ?? 0, isWhole = done == Int(total)
    if let heavy = found.removeValue(forKey: "memoria")?.first { print("dos-iphone: DETENIDO, un proceso pasó de \(limit) MB (historia \(heavy.seed), \(heavy.detail) MB)") }
    let clashed = found.removeValue(forKey: "choca")?.count ?? 0
    let apart = found.filter { $0.key.hasPrefix("aparte") }.values.map(\.count).reduce(0, +)
    let bad = found.values.map(\.count).reduce(0, +) - apart
    print("dos-iphone: \(isWhole ? "" : "INCOMPLETA, \(done) de ")\(total) historias\(CommandLine.arguments.contains("--uno") ? " de un solo iPhone" : "") en \(Int(Date().timeIntervalSince(start))) s, \(clashed) con choque, \(bad) mal, \(apart) aparte")
    for (what, all) in found.sorted(by: { $0.value.count > $1.value.count }) {
        let few = all.sorted { $0.seed < $1.seed }.prefix(4).map { "\($0.seed)" }.joined(separator: ", ")
        print("  \(what): \(all.count) (semillas \(few))")
    }
    exit(bad == 0 && isWhole ? 0 : 1)
}

try MainActor.assumeIsolated { try main() }
