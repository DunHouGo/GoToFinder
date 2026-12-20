import Foundation
import GoToFinderKit

enum PanelClassifierTests {
    static func register(_ suite: TestSuite) {
        suite.test("open-panel identifier") {
            let attrs = PanelAttributes(identifier: "open-panel", title: "Open",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "Open"])
            try expectEqual(PanelClassifier.classify(attrs), .open)
        }

        suite.test("save-panel identifier") {
            let attrs = PanelAttributes(identifier: "save-panel", title: "Save",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "Save"])
            try expectEqual(PanelClassifier.classify(attrs), .save)
        }

        suite.test("folder picker by button") {
            let attrs = PanelAttributes(identifier: "open-panel", title: "Choose",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "Choose Folder"])
            try expectEqual(PanelClassifier.classify(attrs), .folderPicker)
        }

        suite.test("chinese open title fallback") {
            let attrs = PanelAttributes(identifier: nil, title: "打开",
                                        subrole: "AXStandardWindow", buttonTitles: ["取消", "打开"])
            try expectEqual(PanelClassifier.classify(attrs), .open)
        }

        suite.test("chinese save title fallback") {
            let attrs = PanelAttributes(identifier: nil, title: "另存为",
                                        subrole: "AXStandardWindow", buttonTitles: ["取消", "存储"])
            try expectEqual(PanelClassifier.classify(attrs), .save)
        }

        suite.test("english title fallback") {
            let attrs = PanelAttributes(identifier: nil, title: "Save As",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "Save"])
            try expectEqual(PanelClassifier.classify(attrs), .save)
        }

        suite.test("sheet shape without readable title") {
            let attrs = PanelAttributes(identifier: nil, title: "",
                                        subrole: "AXSheet", buttonTitles: ["Cancel", "Open"])
            try expectEqual(PanelClassifier.classify(attrs), .open)
        }

        suite.test("non panel rejected") {
            let attrs = PanelAttributes(identifier: "preferences-window", title: "Preferences",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "OK"])
            try expectNil(PanelClassifier.classify(attrs))
        }

        suite.test("unreadable title without sheet subrole rejected") {
            let attrs = PanelAttributes(identifier: nil, title: "Untitled",
                                        subrole: "AXStandardWindow", buttonTitles: ["Cancel", "Open"])
            try expectNil(PanelClassifier.classify(attrs))
        }

        suite.test("maybePanel matches every classifier keyword and untitled sheets") {
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "Export", role: "AXWindow"),
                       "Export title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "导出", role: "AXWindow"),
                       "导出 title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "Choose Folder", role: "AXWindow"),
                       "Choose title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "选择", role: "AXWindow"),
                       "选择 title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "儲存", role: "AXWindow"),
                       "儲存 title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "另存為", role: "AXWindow"),
                       "另存為 title must pass pre-filter")
            try expect(PanelClassifier.maybePanel(identifier: nil, title: "", role: "AXSheet"),
                       "untitled AXSheet must pass pre-filter for Cancel+Open/Save fallback")
            try expect(!PanelClassifier.maybePanel(identifier: "main-window", title: "README.md", role: "AXWindow"),
                       "ordinary document window stays filtered out")
        }

        suite.test("panel window matcher selects matching sheet without falling back to host window") {
            let host = PanelWindowCandidate(role: "AXWindow", identifier: "editor-window",
                                            title: "Document.swift",
                                            frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
            let saveSheet = PanelWindowCandidate(role: "AXSheet", identifier: "save-panel",
                                                 title: "Save",
                                                 frame: CGRect(x: 300, y: 200, width: 600, height: 420))
            let matched = PanelWindowMatcher.matchIndex(
                in: [host, saveSheet],
                identifier: "save-panel",
                title: "Save",
                frame: CGRect(x: 300, y: 200, width: 600, height: 420))
            try expectEqual(matched, 1, "must pick save sheet, never host window")

            let missing = PanelWindowMatcher.matchIndex(
                in: [host],
                identifier: "save-panel",
                title: "Save",
                frame: CGRect(x: 300, y: 200, width: 600, height: 420))
            try expectNil(missing, "must not return unrelated host document window when sheet is absent")
        }
    }
}
