import AppKit
import ApplicationServices

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    let r = AXUIElementCopyAttributeValue(el, name as CFString, &v)
    if r != .success { return nil }
    return v
}

func str(_ el: AXUIElement, _ name: String) -> String? {
    guard let v = attr(el, name) else { return nil }
    if let s = v as? String { return s }
    return nil
}

func dumpTree(_ el: AXUIElement, depth: Int, maxDepth: Int, out: inout [String]) {
    if depth > maxDepth { return }
    let indent = String(repeating: "  ", count: depth)
    var role = str(el, kAXRoleAttribute) ?? "?"
    var subrole = str(el, kAXSubroleAttribute) ?? ""
    var title = str(el, kAXTitleAttribute) ?? ""
    var value = ""
    if let v = attr(el, kAXValueAttribute), let s = v as? String { value = s }
    var desc = str(el, kAXDescriptionAttribute) ?? ""
    var ident = str(el, kAXIdentifierAttribute) ?? ""
    out.append("\(indent)- role=\(role) subrole=\(subrole) title=\(title) value=\(value) desc=\(desc) id=\(ident)")

    // print extra attributes that look path/url related
    var namesRef: CFArray?
    if AXUIElementCopyAttributeNames(el, &namesRef) == .success, let names = namesRef as? [String] {
        let interesting = names.filter { n in
            let lower = n.lowercased()
            return lower.contains("path") || lower.contains("url") || lower.contains("folder") || lower.contains("directory")
        }
        if !interesting.isEmpty {
            for n in interesting {
                if let v = attr(el, n) {
                    out.append("\(indent)    * \(n) = \(v)")
                }
            }
        }
    }

    if let children = attr(el, kAXChildrenAttribute) as? [AXUIElement] {
        out.append("\(indent)  children=\(children.count)")
        for c in children {
            dumpTree(c, depth: depth + 1, maxDepth: maxDepth, out: &out)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/axdump.txt"
let targetPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/Users/dunhou/Documents"

let panel = NSOpenPanel()
panel.canChooseFiles = true
panel.canChooseDirectories = true
panel.allowsMultipleSelection = false
panel.directoryURL = URL(fileURLWithPath: targetPath)
panel.message = "AXDUMP TEST PANEL"

DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
    panel.begin { _ in }
}

DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
    var out: [String] = ["# AX dump of own NSOpenPanel", "pid=\(getpid())"]
    let appEl = AXUIElementCreateApplication(getpid())
    dumpTree(appEl, depth: 0, maxDepth: 8, out: &out)

    // Also dump system-wide focused element (may need accessibility permission)
    let sys = AXUIElementCreateSystemWide()
    if let focused = attr(sys, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() {
        out.append("")
        out.append("## System-wide focused element")
        dumpTree(focused as! AXUIElement, depth: 0, maxDepth: 4, out: &out)
    } else {
        out.append("")
        out.append("## System-wide focused element: unavailable (permission or none)")
    }

    try? out.joined(separator: "\n").write(toFile: outputPath, atomically: true, encoding: .utf8)
    exit(0)
}

app.run()
