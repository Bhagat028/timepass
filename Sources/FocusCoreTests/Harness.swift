import Foundation

var failureCount = 0

func check(_ condition: Bool, _ label: String) {
    if condition {
        print("  ok  \(label)")
    } else {
        failureCount += 1
        print("FAIL  \(label)")
    }
}

func equal<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
    if actual == expected {
        print("  ok  \(label)")
    } else {
        failureCount += 1
        print("FAIL  \(label)\n        got: \(actual)\n      want: \(expected)")
    }
}

func finish() -> Never {
    print(failureCount == 0 ? "\nall passed" : "\n\(failureCount) failed")
    exit(failureCount == 0 ? 0 : 1)
}
