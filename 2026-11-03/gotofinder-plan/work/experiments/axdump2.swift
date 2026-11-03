import AppKit
import ApplicationServices

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    let r = AXUIElementCopyAttributeValue(el, name as CFString, &v)
    if r != .success { return nil }
    return v
}

func describe(_ v: CFTypeRef?) -> String {
    guard let v else { return "<nil>" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    if CFGetTypeID(v) == AXUIElementGetTypeID() { return "<AXUIElement>" }
    if CFGetTypeID(v) == AXValueGetTypeID() { return "<AXValue>" }
    if let a = v as? [Any] { return "array(\(a.count))" }
    return "\(v)"
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/axdump2.txt"
let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "open"

var panel: NSSavePanel
if mode == "save" {
    let p = NSSavePanel()
    p.nameFieldStringValue = "test.txt"
    p.directoryURL = URL(fileURLWithPath: "/Users/dunhou/Documents")
    panel = p
} else {
    let p = NSOpenPanel()
    p.canChooseFiles = true
    p.canChooseDirectories = true
    p.directoryURL = URL(fileURLWithPath: "/Users/dunhou/Documents")
    panel = p
}
panel.message = "AXDUMP TEST PANEL"

DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
    panel.begin { _ in }
}

DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
    var out: [String] = ["# mode=\(mode) pid=\(getpid())"]

    let appEl = AXUIElementCreateApplication(getpid())
    var windowsRef: CFTypeRef?
    AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef)
    let windows = windowsRef as? [AXUIElement] ?? []
    out.append("windows=\(windows.count)")

    for (i, w) in windows.enumerated() {
        out.append("## window[\(i)]")
        var namesRef: CFArray?
        if AXUIElementCopyAttributeNames(w, &namesRef) == .success, let names = namesRef as? [String] {
            for n in names {
                out.append("  \(n) = \(describe(attr(w, n)))")
            }
        } else {
            out.append("  <attribute names unavailable>")
        }

        // sheets
        var sheetsRef: CFTypeRef?
        let sheetResult = AXUIElementCopyAttributeValue(w, "AXSheets" as CFString, &sheetsRef)
        out.append("  AXSheets result=\(sheetResult.rawValue) count=\((sheetsRef as? [AXUIElement])?.count ?? 0)")

        // children detail
        var childrenRef: CFTypeRef?
        let childResult = AXUIElementCopyAttributeValue(w, kAXChildrenAttribute as CFString, &childrenRef)
        let children = childrenRef as? [AXUIElement] ?? []
        out.append("  children result=\(childResult.rawValue) count=\(children.count)")
        for (j, c) in children.enumerated() {
            var roleRef: CFTypeRef?
            let roleResult = AXUIElementCopyAttributeValue(c, kAXRoleAttribute as CFString, &roleRef)
            var cnamesRef: CFArray?
            let namesResult = AXUIElementCopyAttributeNames(c, &cnamesRef)
            let cnames = cnamesRef as? [String] ?? []
            out.append("  child[\(j)] roleResult=\(roleResult.rawValue) role=\(describe(roleRef)) namesResult=\(namesResult.rawValue) names=\(cnames.joined(separator: ","))")
        }
    }

    // The XPC service process, if any
    out.append("")
    out.append("## processes matching openAndSavePanel")
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/ps")
    task.arguments = ["-axo", "pid,comm"]
    let pipe = Pipe()
    task.standardOutput = pipe
    try? task.run()
    task.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let text = String(data: data, encoding: .utf8) ?? ""
    for line in text.split(separator: "\n") where line.lowercased().contains("openandsavepanel") {
        out.append(String(line))
    }

    try? out.joined(separator: "\n").write(toFile: outputPath, atomically: true, encoding: .utf8)
    exit(0)
}

app.run()
