import GoToFinderKit

/// 浮层“当前目录” chip 的两段式取值：显示时先给兜底值，AX 读取在后台完成后再回写。
/// 代际令牌保证换了面板 / 换了目录 / 浮层已关闭时，旧读取结果不会覆盖新状态。
func registerPanelDirectoryChipTests() {
    let suite = suite("PanelDirectoryChip")

    suite.test("a stale read cannot overwrite the new panel's directory") {
        var chip = PanelDirectoryChipState()
        let first = chip.beginDisplay(fallback: "/finder")
        _ = chip.beginDisplay(fallback: "/finder")

        let accepted = chip.complete(token: first.token, resolved: "/old/panel")
        try expect(!accepted, "old generation must be rejected")
        try expectEqual(chip.displayed, "/finder", "chip")

        let second = chip.beginDisplay(fallback: "/finder")
        try expect(chip.complete(token: second.token, resolved: "/new/panel"),
                   "current generation must be accepted")
        try expectEqual(chip.displayed, "/new/panel", "chip")
    }

    suite.test("closing the overlay drops an in-flight read") {
        var chip = PanelDirectoryChipState()
        let pending = chip.beginDisplay(fallback: "/finder")
        chip.invalidate()

        try expect(!chip.complete(token: pending.token, resolved: "/late/panel"),
                   "a read that lands after close must be dropped")
        try expectEqual(chip.displayed, "/finder", "chip")
    }

    suite.test("a failed read keeps the fallback value") {
        var chip = PanelDirectoryChipState()
        let pending = chip.beginDisplay(fallback: "/finder")

        try expect(chip.complete(token: pending.token, resolved: nil),
                   "the current generation still owns the write-back")
        try expectEqual(chip.displayed, "/finder", "chip")
    }

    suite.test("refresh keeps the visible chip until the new read lands") {
        var chip = PanelDirectoryChipState()
        let shown = chip.beginDisplay(fallback: "/finder")
        _ = chip.complete(token: shown.token, resolved: "/panel/before")

        let refresh = chip.beginRefresh(fallback: "/finder")
        try expectEqual(chip.displayed, "/panel/before", "chip must not flash the fallback")
        try expect(!chip.complete(token: shown.token, resolved: "/panel/stale"),
                   "the read from before the refresh must be dropped")
        try expect(chip.complete(token: refresh, resolved: "/panel/after"),
                   "the refreshed read is current")
        try expectEqual(chip.displayed, "/panel/after", "chip")
    }
}
