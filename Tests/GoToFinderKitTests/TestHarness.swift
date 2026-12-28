import Foundation

/// 极简测试框架：本机只有 Command Line Tools，没有 XCTest 模块。
/// 用法与 XCTest 接近：suite / test / expect*，失败抛错，runner 汇总并以非零码退出。
struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func failure(_ message: String, file: String = #filePath, line: Int = #line) -> TestFailure {
    TestFailure(description: "\(message)  [\(URL(fileURLWithPath: file).lastPathComponent):\(line)]")
}

func expect(_ condition: Bool, _ message: String,
            file: String = #filePath, line: Int = #line) throws {
    if !condition { throw failure(message, file: file, line: line) }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "",
                               file: String = #filePath, line: Int = #line) throws {
    guard actual == expected else {
        throw failure("\(label.isEmpty ? "" : label + ": ")expected \(expected), got \(actual)",
                      file: file, line: line)
    }
}

func expectEqual<T: FloatingPoint>(_ actual: T, _ expected: T, accuracy: T, _ label: String = "",
                                   file: String = #filePath, line: Int = #line) throws {
    guard abs(actual - expected) <= accuracy else {
        throw failure("\(label.isEmpty ? "" : label + ": ")expected \(expected) ± \(accuracy), got \(actual)",
                      file: file, line: line)
    }
}

func expectGreaterThan<T: Comparable>(_ actual: T, _ threshold: T, _ label: String = "",
                                      file: String = #filePath, line: Int = #line) throws {
    guard actual > threshold else {
        throw failure("\(label.isEmpty ? "" : label + ": ")expected > \(threshold), got \(actual)",
                      file: file, line: line)
    }
}

func expectGreaterThanOrEqual<T: Comparable>(_ actual: T, _ threshold: T, _ label: String = "",
                                             file: String = #filePath, line: Int = #line) throws {
    guard actual >= threshold else {
        throw failure("\(label.isEmpty ? "" : label + ": ")expected >= \(threshold), got \(actual)",
                      file: file, line: line)
    }
}

func expectLessThanOrEqual<T: Comparable>(_ actual: T, _ threshold: T, _ label: String = "",
                                          file: String = #filePath, line: Int = #line) throws {
    guard actual <= threshold else {
        throw failure("\(label.isEmpty ? "" : label + ": ")expected <= \(threshold), got \(actual)",
                      file: file, line: line)
    }
}

func expectNil<T>(_ value: T?, _ label: String = "",
                  file: String = #filePath, line: Int = #line) throws {
    if value != nil { throw failure("\(label.isEmpty ? "" : label + ": ")expected nil, got \(String(describing: value))", file: file, line: line) }
}

func expectNotNil<T>(_ value: T?, _ label: String = "",
                     file: String = #filePath, line: Int = #line) throws -> T {
    guard let value else { throw failure("\(label.isEmpty ? "" : label + ": ")expected non-nil", file: file, line: line) }
    return value
}

struct TestCase {
    let name: String
    let body: () async throws -> Void
}

final class TestSuite {
    let name: String
    private(set) var cases: [TestCase] = []

    init(_ name: String) {
        self.name = name
    }

    func test(_ name: String, _ body: @escaping () async throws -> Void) {
        cases.append(TestCase(name: name, body: body))
    }
}

var allSuites: [TestSuite] = []

func suite(_ name: String) -> TestSuite {
    let s = TestSuite(name)
    allSuites.append(s)
    return s
}

private let temporarySuitesLock = NSLock()
private var temporarySuites: [String] = []

/// 测试用的一次性 UserDefaults；跑完由 runner 删掉，不在 ~/Library/Preferences 里堆文件。
func temporaryDefaults(_ prefix: String) -> UserDefaults {
    temporaryDefaults(named: "\(prefix)-\(UUID().uuidString)")!
}

/// 需要用同一个名字重新打开时用这个；同样会在跑完后删除。
func temporaryDefaults(named name: String) -> UserDefaults? {
    temporarySuitesLock.lock()
    temporarySuites.append(name)
    temporarySuitesLock.unlock()
    return UserDefaults(suiteName: name)
}

private func removeTemporaryDefaults() {
    let preferences = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences")
    for name in temporarySuites {
        UserDefaults.standard.removePersistentDomain(forName: name)
        CFPreferencesAppSynchronize(name as CFString)
        try? FileManager.default.removeItem(at: preferences.appendingPathComponent("\(name).plist"))
    }
}

func runAllSuites() async -> Never {
    let filter = commandLineValue("--filter")?.lowercased()
    let listOnly = CommandLine.arguments.contains("--list")

    if listOnly {
        for testSuite in allSuites {
            for testCase in testSuite.cases {
                print("\(testSuite.name).\(testCase.name)")
            }
        }
        exit(0)
    }

    func matches(_ suiteName: String, _ caseName: String) -> Bool {
        guard let filter else { return true }
        return "\(suiteName).\(caseName)".lowercased().contains(filter)
    }

    var total = 0
    var failed = 0
    var failures: [String] = []
    var matchedAny = false
    for testSuite in allSuites {
        let cases = testSuite.cases.filter { matches(testSuite.name, $0.name) }
        guard !cases.isEmpty else { continue }
        matchedAny = true
        print("\n▶ \(testSuite.name)")
        for testCase in cases {
            total += 1
            do {
                try await testCase.body()
                print("  ✓ \(testCase.name)")
            } catch {
                failed += 1
                failures.append("[\(testSuite.name).\(testCase.name)] \(error)")
                print("  ✗ \(testSuite.name).\(testCase.name)\n    \(error)")
            }
        }
    }

    if let filter, !matchedAny {
        print("\nno test matched --filter \"\(filter)\"")
        exit(2)
    }

    if !failures.isEmpty {
        print("\nFAILED CASES")
        for line in failures { print("  - \(line)") }
    }
    print("\n────────────────────────")
    print("\(total - failed)/\(total) passed, \(failed) failed")
    removeTemporaryDefaults()
    exit(failed == 0 ? 0 : 1)
}

private func commandLineValue(_ flag: String) -> String? {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}
