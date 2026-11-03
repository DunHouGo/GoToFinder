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
    }
}
