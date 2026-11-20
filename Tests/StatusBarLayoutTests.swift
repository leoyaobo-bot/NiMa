import Foundation

@main
struct StatusBarLayoutTests {
    static func main() async {
        precondition(StatusBarTray.isOnline(drawn: true, shown: true, collected: false, running: true, seen: true))
        precondition(!StatusBarTray.isOnline(drawn: false, shown: true, collected: false, running: true, seen: false))
        precondition(StatusBarTray.isOnline(drawn: false, shown: false, collected: true, running: true, seen: true))
        precondition(!StatusBarTray.isOnline(drawn: false, shown: false, collected: true, running: false, seen: true))
        precondition(!StatusBarTray.isOnline(drawn: false, shown: false, collected: true, running: true, seen: false))
        precondition(StatusBarTray.isOnline(drawn: nil, shown: true, collected: false, running: true, seen: true))
        let weChat = URL(fileURLWithPath: "/Applications/WeChat.app")
        let helper = weChat.appendingPathComponent("Contents/MacOS/WeChatAppEx.app")
        precondition(StatusBarTray.belongsToApplication(weChat, root: weChat))
        precondition(StatusBarTray.belongsToApplication(helper, root: weChat))
        precondition(!StatusBarTray.belongsToApplication(URL(fileURLWithPath: "/Applications/WeChat.app-copy"), root: weChat))
        let codex = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        let nestedControl = codex.appendingPathComponent("Contents/Resources/Codex Computer Use.app")
        let nestedOwner = nestedControl.appendingPathComponent("Contents/Helpers/Agent.app")
        precondition(!StatusBarTray.belongsToApplication(nestedControl, root: codex, independentRoots: [nestedControl]))
        precondition(!StatusBarTray.belongsToApplication(nestedOwner, root: codex, independentRoots: [nestedControl]))
        precondition(StatusBarTray.belongsToApplication(nestedOwner, root: nestedControl, independentRoots: [codex, nestedControl]))
        precondition(StatusBarTray.belongsToApplication(helper, root: weChat, independentRoots: [nestedControl]))
        let inputMenu = StatusBarManager.Item(id: "controlcenter-textInput-id", title: "输入法", symbol: "keyboard", shown: true)
        let sogou = StatusBarManager.Item(id: "app:SogouInput", title: "SogouInput", symbol: "app", shown: true)
        precondition(inputMenu.isSystemInputMenu && !inputMenu.usesNativeGlyph)
        precondition(!sogou.isSystemInputMenu && sogou.usesNativeGlyph)
        let codexHelper = URL(fileURLWithPath: "/tmp/Codex Computer Use.app")
        precondition(StatusBarTray.matchesApplication("Codex Computer Use", runningName: "ChatGPT Computer Use", bundleURL: codexHelper))
        precondition(!StatusBarTray.matchesApplication("ChatGPT", runningName: "ChatGPT Computer Use", bundleURL: codexHelper))
        precondition(StatusBarTray.displayName("ChatGPT", bundleIdentifier: "com.openai.codex") == "Codex (ChatGPT)")
        precondition(StatusBarTray.displayName("Codex Computer Use", bundleIdentifier: "com.openai.sky.CUAService") == "Codex Computer Use")
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        precondition(StatusBarTray.isRendered(CGRect(x: 1200, y: 0, width: 28, height: 24), displays: [display]))
        precondition(!StatusBarTray.isRendered(CGRect(x: 1200, y: 0, width: 0, height: 24), displays: [display]))
        precondition(!StatusBarTray.isRendered(CGRect(x: -10000, y: 0, width: 28, height: 24), displays: [display]))
        let icon = CGRect(x: 1200, y: 0, width: 28, height: 24)
        let bar = [StatusBarEntry(owner: 10, frame: icon)]
        let visible = [bar + [StatusBarEntry(owner: 42, frame: icon.offsetBy(dx: -30, dy: 0))]]
        var observation = StatusBarHideObservation(owners: [42])
        precondition(observation.record(visible) == true)
        precondition(observation.record([bar, []]) == nil)
        precondition(observation.record([bar]) == nil)
        precondition(observation.record([bar]) == false)
        precondition(observation.record(nil) == nil)
        precondition(observation.record([bar]) == nil)
        precondition(observation.record([bar, visible[0]]) == true)
        precondition(observation.record([bar + [StatusBarEntry(owner: 42, frame: .zero)]]) == nil)
        precondition(StatusBarControlValue.priority(role: "AXSwitch") > StatusBarControlValue.priority(role: "AXRow"))
        precondition(StatusBarControlValue.priority(role: "AXCheckBox") > StatusBarControlValue.priority(role: "AXButton"))
        print("Status bar presence and hidden state checks passed.")

        let pendingHide = StatusBarToggleFeedback(id: "wechat", collecting: true)
        precondition(StatusBarToggleFeedback.state(for: "wechat", collected: false, pending: pendingHide) == .hiding)
        precondition(StatusBarToggleFeedback.state(for: "codex", collected: false, pending: pendingHide) == .visible)
        precondition(StatusBarToggleFeedback.state(for: "wechat", collected: true, pending: nil) == .hidden)
        precondition(StatusBarToggleFeedback.state(for: "wechat", collected: false, pending: nil) == .visible)
        let pendingRestore = StatusBarToggleFeedback(id: "wechat", collecting: false)
        precondition(StatusBarToggleFeedback.state(for: "wechat", collected: true, pending: pendingRestore) == .restoring)
        precondition(StatusBarToggleFeedback.state(for: "wechat", collected: true, pending: nil) == .hidden)
        print("Status bar feedback covers pending changes, confirmed changes, and rollbacks.")

        let suite = "StatusBarTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["legacy"], forKey: "CollectedStatusBarItems")
        let initial = StatusBarPreferences(defaults: defaults)
        precondition(initial.collected == ["legacy"])
        precondition(initial.restorationPending == ["legacy"])

        initial.recordCollection("recent", enabled: true)
        initial.prepareToHide("recent")
        initial.recordRestored("legacy")
        let nextLaunch = StatusBarPreferences(defaults: defaults)
        precondition(nextLaunch.collected == ["legacy", "recent"])
        precondition(nextLaunch.restorationPending == ["recent"])

        nextLaunch.recordRestored("recent")
        let afterQuit = StatusBarPreferences(defaults: defaults)
        precondition(afterQuit.collected == ["legacy", "recent"])
        precondition(afterQuit.restorationPending.isEmpty)
        afterQuit.recordCollection("recent", enabled: false)
        precondition(StatusBarPreferences(defaults: defaults).collected == ["legacy"])
        print("Status bar selection and restoration persistence checks passed.")

        var checks = 0
        let granted = await StatusBarPermission.recheck(retries: 3, interval: .zero) {
            checks += 1
            return checks == 3
        }
        precondition(granted && checks == 3)
        checks = 0
        let denied = await StatusBarPermission.recheck(retries: 2, interval: .zero) {
            checks += 1
            return false
        }
        precondition(!denied && checks == 3)
        print("Accessibility recheck handles delayed grants and continuing denials.")
        precondition(!StatusBarRefreshSource.panel.mayOpenSettings)
        precondition(StatusBarRefreshSource.launch.mayOpenSettings)
        precondition(StatusBarRefreshSource.permissionGranted.mayOpenSettings)
        precondition(StatusBarRefreshSource.afterPermissionCheck(wasTrusted: false, trusted: true) == .permissionGranted)
        precondition(StatusBarRefreshSource.afterPermissionCheck(wasTrusted: true, trusted: true) == .panel)
        precondition(StatusBarRefreshSource.afterPermissionCheck(wasTrusted: true, trusted: false) == nil)
        precondition(StatusBarRefreshSource.afterPermissionCheck(wasTrusted: false, trusted: false) == nil)
        print("Panel refresh opens settings only for initial authorization setup.")

        let hiddenSettings = StatusBarSettingsOpen.configuration(hasVisibleWindow: false)
        precondition(hiddenSettings.hides && !hiddenSettings.activates && !hiddenSettings.promptsUserIfNeeded)
        let visibleSettings = StatusBarSettingsOpen.configuration(hasVisibleWindow: true)
        precondition(!visibleSettings.hides && !visibleSettings.activates && !visibleSettings.promptsUserIfNeeded)
        print("Automatic settings navigation hides a new window and preserves an open window.")

        precondition(StatusBarControlValue.title([" ", "微信"]) == "微信")
        precondition(StatusBarControlValue.title(["", "Codex Computer Use"]) == "Codex Computer Use")
        precondition(StatusBarControlValue.title([" ", nil]) == nil)
        precondition(StatusBarControlValue.visibility("on") == true)
        precondition(StatusBarControlValue.visibility("off") == false)
        precondition(StatusBarControlValue.visibility(NSNumber(value: 1)) == true)
        precondition(StatusBarControlValue.visibility(NSNumber(value: 2)) == nil)
        precondition(StatusBarControlValue.visibility("立即重置") == nil)
        print("Menu bar settings labels and switch values passed.")

    }
}
