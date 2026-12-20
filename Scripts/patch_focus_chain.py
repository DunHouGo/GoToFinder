#!/usr/bin/env python3
import sys

path = "Sources/GoToFinderKit/OverlayFocusChain.swift"
with open(path, "rb") as f:
    content = f.read().decode("utf-8")

old = (
    "\u30fb\u30fb\u30fb\u7b2c\u4e00\uff0c\u7b26\u5408\u201c\u5c31\u8fd1\u8df3\u8f6c\u201d\uff1b\u9f7f\u8f6e/\u7701\u7565\u53f7\u662f\u6d6e\u5c42\u81ea\u8eab\u7684\u547d\u4ee4\uff0c\u653e\u5728\u76ee\u5f55\u4e4b\u540e\uff1b\r\n"
    "/// \u5c55\u5f00\u9762\u677f\u884c\u662f\u6700\u540e\u4e00\u5c42\uff0c\u53ea\u5728\u9762\u677f\u53ef\u89c1\u65f6\u5165\u94fe\uff0c\u907f\u514d\u7126\u70b9\u843d\u5230\u770b\u4e0d\u89c1\u7684\u63a7\u4ef6\u3002\r\n"
    "public enum OverlayFocusChain {\r\n"
    "    public static func elements(chipIDs: [Int64], hasGear: Bool, hasOverflow: Bool,\r\n"
    "                                expansionRowCount: Int) -> [OverlayFocusElement] {\r\n"
    "        var chain: [OverlayFocusElement] = [.searchField]\r\n"
    "        chain.append(contentsOf: chipIDs.map { .chip($0) })\r\n"
    "        if hasGear { chain.append(.gear) }\r\n"
    "        if hasOverflow { chain.append(.overflow) }\r\n"
    "        if expansionRowCount > 0 {\r\n"
    "            chain.append(contentsOf: (0..<expansionRowCount).map { .expansionRow($0) })\r\n"
    "        }\r\n"
    "        return chain\r\n"
    "    }\r\n"
)

if old in content:
    new = (
        "\u30fb\u30fb\u30fb\u7b2c\u4e00\uff0c\u7b26\u5408\u201c\u5c31\u8fd1\u8df3\u8f6c\u201d\uff1b+N \u662f\u82af\u7247\u6ea2\u51fa\u5165\u53e3\uff0c\u5728\u82af\u7247\u672b\u5c3e\uff1b\r\n"
        "/// \u9f7f\u8f6e/\u7701\u7565\u53f7\u662f\u6d6e\u5c42\u81ea\u8eab\u7684\u547d\u4ee4\uff0c\u653e\u5728\u76ee\u5f55\u4e4b\u540e\uff1b\r\n"
        "/// \u5c55\u5f00\u9762\u677f\u884c\u662f\u6700\u540e\u4e00\u5c42\uff0c\u53ea\u5728\u9762\u677f\u53ef\u89c1\u65f6\u5165\u94fe\uff0c\u907f\u514d\u7126\u70b9\u843d\u5230\u770b\u4e0d\u89c1\u7684\u63a7\u4ef6\u3002\r\n"
        "public enum OverlayFocusChain {\r\n"
        "    public static func elements(chipIDs: [Int64], hasGear: Bool, hasOverflow: Bool,\r\n"
        "                                hasMoreChips: Bool = false,\r\n"
        "                                expansionRowCount: Int) -> [OverlayFocusElement] {\r\n"
        "        var chain: [OverlayFocusElement] = [.searchField]\r\n"
        "        chain.append(contentsOf: chipIDs.map { .chip($0) })\r\n"
        "        if hasMoreChips { chain.append(.moreChips) }\r\n"
        "        if hasGear { chain.append(.gear) }\r\n"
        "        if hasOverflow { chain.append(.overflow) }\r\n"
        "        if expansionRowCount > 0 {\r\n"
        "            chain.append(contentsOf: (0..<expansionRowCount).map { .expansionRow($0) })\r\n"
        "        }\r\n"
        "        return chain\r\n"
        "    }\r\n"
    )
    content = content.replace(old, new, 1)
    print("Step 1: elements() updated OK")
else:
    print("Step 1: NOT FOUND, trying fallback...")
    # Try to find the closing brace of advance() and add allowsListMovement after
    idx = content.find("public enum OverlayFocusChain {")
    if idx < 0:
        print("Cannot find OverlayFocusChain enum"); sys.exit(1)
    print("Found OverlayFocusChain at index", idx)
    # Show surrounding text
    print(repr(content[idx:idx+500]))
    sys.exit(1)

# Step 2: add allowsListMovement before the closing brace of OverlayFocusChain
# Find "    }\n}" which closes advance() and the enum
old2 = (
    "        return elements[next]\r\n"
    "    }\r\n"
    "}\r\n"
    "\r\n"
    "/// \u6fc0\u6d3b\u952e\uff08\u7a7a\u683c / Return\uff09\u5728\u7126\u70b9\u5143\u7d20\u4e0a\u7684\u8bed\u4e49\u3002\u7d2f\u5206\u6d3e\uff0c\u4e0d\u78b0 UI\u3002"
)
new2 = (
    "        return elements[next]\r\n"
    "    }\r\n"
    "\r\n"
    "    /// \u65b9\u5411\u952e\u662f\u5426\u5141\u8bb8\u6eda\u52a8\u5217\u8868\u3002\r\n"
    "    /// chip\u3001+N\u3001\u9f7f\u8f6e\u3001\u7701\u7565\u53f7\u83b7\u5f97\u7126\u70b9\u65f6\uff0c\u2191\u2193 \u5e94\u5728\u7126\u70b9\u94fe\u5185\u5faa\u73af\u800c\u4e0d\u662f\u79fb\u52a8\u5217\u8868\u9009\u4e2d\u9879\u3002\r\n"
    "    public static func allowsListMovement(focusedElement: OverlayFocusElement?) -> Bool {\r\n"
    "        switch focusedElement {\r\n"
    "        case .chip, .moreChips, .gear, .overflow:\r\n"
    "            return false\r\n"
    "        default:\r\n"
    "            return true\r\n"
    "        }\r\n"
    "    }\r\n"
    "}\r\n"
    "\r\n"
    "/// \u6fc0\u6d3b\u952e\uff08\u7a7a\u683c / Return\uff09\u5728\u7126\u70b9\u5143\u7d20\u4e0a\u7684\u8bed\u4e49\u3002\u7d2f\u5206\u6d3e\uff0c\u4e0d\u78b0 UI\u3002"
)
if old2 in content:
    content = content.replace(old2, new2, 1)
    print("Step 2: allowsListMovement added OK")
else:
    print("Step 2: allowsListMovement target not found")
    idx2 = content.find("return elements[next]")
    print(repr(content[idx2:idx2+200]))
    sys.exit(1)

# Step 3: add .showMoreChipsMenu to OverlayFocusAction
old3 = (
    "public enum OverlayFocusAction: Equatable, Sendable {\r\n"
    "    case beginTextInput\r\n"
    "    case openSettings\r\n"
    "    case showOverflowMenu\r\n"
    "    case jumpChip(Int64)\r\n"
    "    case openRow(Int)\r\n"
    "}"
)
new3 = (
    "public enum OverlayFocusAction: Equatable, Sendable {\r\n"
    "    case beginTextInput\r\n"
    "    case openSettings\r\n"
    "    case showOverflowMenu\r\n"
    "    /// +N 按钮弹出芯片溢出菜单（区别于 showOverflowMenu 的主 … 菜单）。\r\n"
    "    case showMoreChipsMenu\r\n"
    "    case jumpChip(Int64)\r\n"
    "    case openRow(Int)\r\n"
    "}"
)
if old3 in content:
    content = content.replace(old3, new3, 1)
    print("Step 3: showMoreChipsMenu added OK")
else:
    print("Step 3: OverlayFocusAction target not found")
    idx3 = content.find("OverlayFocusAction")
    print(repr(content[idx3:idx3+300]))
    sys.exit(1)

# Step 4: add .moreChips case to OverlayFocusActivation.action
old4 = (
    "        case .gear: return .openSettings\r\n"
    "        case .overflow: return .showOverflowMenu\r\n"
    "        case .expansionRow(let index): return .openRow(index)\r\n"
)
new4 = (
    "        case .gear: return .openSettings\r\n"
    "        case .moreChips: return .showMoreChipsMenu\r\n"
    "        case .overflow: return .showOverflowMenu\r\n"
    "        case .expansionRow(let index): return .openRow(index)\r\n"
)
if old4 in content:
    content = content.replace(old4, new4, 1)
    print("Step 4: moreChips action case added OK")
else:
    print("Step 4: activation case target not found")
    idx4 = content.find("case .gear: return .openSettings")
    print(repr(content[idx4:idx4+200]))
    sys.exit(1)

with open(path, "wb") as f:
    f.write(content.encode("utf-8"))
print("All patches written successfully")
