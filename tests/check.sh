#!/bin/zsh
set -eu
repo_dir=${0:A:h:h}
node "$repo_dir/tests/WorkspaceChecks.js"
check_dir=$(mktemp -d /tmp/mobli-checks.XXXXXX)
trap 'rm -f "$check_dir/CalendarModel.swift" "$check_dir/calendar-day-checks" "$check_dir/AgendaAPI.swift" "$check_dir/agenda-api-checks" "$check_dir/PinPlacement.swift" "$check_dir/pin-placement-checks" "$check_dir/Activity.swift" "$check_dir/activity-checks" "$check_dir/StreamModel.swift" "$check_dir/stream-checks" "$check_dir/Owner.swift" "$check_dir/Inbox.swift" "$check_dir/checks" "$check_dir/Discovery.swift" "$check_dir/discovery-checks" "$check_dir/OwnerOrder.swift" "$check_dir/owner-order-checks" "$check_dir/Agenda.swift" "$check_dir/agenda-checks" "$check_dir/recent-branch-checks"; rmdir "$check_dir"' EXIT
# Run the platform-neutral recent-branch discovery regression tests.
xcrun swiftc -parse-as-library "$repo_dir/Sources/RecentBranches.swift" "$repo_dir/tests/RecentBranchChecks.swift" -o "$check_dir/recent-branch-checks"
"$check_dir/recent-branch-checks"
python3 - "$repo_dir/Sources/RepoLauncher.swift" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
menu = source.split("struct RecentBranchMenu: ViewModifier {", 1)[1].split("struct RepositoryRow: View {", 1)[0]
opening = source.split("    func openBranch(_ branch: RecentBranch) {", 1)[1].split("    func openFolder(", 1)[0]
assert 'Text("Recent")' in menu and "index == 0" in menu
assert "RecentBranches.active(at: branch.url, named: branch.name)" in opening
assert source.count(".modifier(RecentBranchMenu(repo: repo, openBranch: openBranch))") == 2
assert 'task.arguments = ["--new-window", url.path]' in source
print("Recent-branch picker wiring checks passed")
PY
# Regression guard: the custom face only changes pinned and owner headings.
python3 - "$repo_dir" <<'PY'
from pathlib import Path
import sys
repo = Path(sys.argv[1])
source = (repo / "Sources/RepoLauncher.swift").read_text()
assert "enum HeadingTypography" in source
assert source.count(".font(HeadingTypography.font(size: 16, weight: headingWeight))") == 2
assert source.count("private var headingWeight: HeadingWeight = .semibold") == 3
assert 'Picker("Heading weight", selection: $headingWeight)' in source
for weight in ("Regular", "Medium", "SemiBold"):
    assert (repo / f"Assets/Fonts/Montserrat-{weight}.otf").stat().st_size > 10_000
build = (repo / "build-app.sh").read_text()
assert '<key>ATSApplicationFontsPath</key><string>Fonts/</string>' in build
assert "Assets/Fonts/Montserrat-Bold.ttf" in build and "Assets/Fonts/OFL.txt" in build
assert (repo / "Assets/Fonts/Montserrat-Bold.ttf").stat().st_size > 10_000
assert "SIL OPEN FONT LICENSE" in (repo / "Assets/Fonts/OFL.txt").read_text()
print("Pinned and organization heading typography checks passed")
PY
# Regression guard: delegate independent clones to Sweetiebot without raising existing windows.
python3 - "$repo_dir/Sources/RepoLauncher.swift" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
launch = source.split('private func openInVSCode(', 1)[1].split('\nenum Palette', 1)[0]
assert 'forResource: "open-workspace", withExtension: "js"' in launch, "Use the bundled Sweetiebot bridge"
assert 'url.path, displayName]' in launch, "Pass the selected checkout to Sweetiebot"
assert '.activateAllWindows' not in launch, "Do not raise existing VS Code windows"
assert 'vsCode.activate(' not in launch and 'yieldActivation(' not in launch, "Leave focus to VS Code"
print("Sweetiebot workspace selected-window launch checks passed")
PY
# Regression guard: activating Mobli follows the current macOS Space, even if
# its existing window is still visible on a different Space.
python3 - "$repo_dir/Sources/RepoLauncher.swift" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
delegate = source.split('@MainActor final class LauncherAppDelegate:', 1)[1].split('@main struct RepoLauncherApp:', 1)[0]
setup, reopen = delegate.split('    func applicationShouldHandleReopen(', 1)
assert 'forName: NSWindow.didBecomeKeyNotification' in setup, "Observe all new launcher windows"
assert setup.count('window.collectionBehavior.insert(.moveToActiveSpace)') >= 2, "Configure each window before subsequent activation"
assert 'removeObserver(launcherWindowObserver)' not in setup, "Observe future windows after the first one"
assert 'hasVisibleWindows _: Bool' in reopen, "Handle Dock reopening even with visible windows"
assert 'guard !flag' not in reopen, "Do not defer to macOS for windows on other Spaces"
assert 'frontWindow.collectionBehavior.insert(.moveToActiveSpace)' in reopen, "Move the chosen window to the active Space"
assert 'frontWindow.makeKeyAndOrderFront(nil)' in reopen, "Raise the chosen window"
assert 'if frontWindow.isMiniaturized' in reopen, "Restore minimized windows"
assert 'for window in windows' not in reopen, "Do not raise every window"
print("Mobli current-desktop activation checks passed")
PY
python3 - "$repo_dir" "$check_dir" <<'PY'
from pathlib import Path
import sys
repo, out = map(Path, sys.argv[1:])
source = (repo / 'Sources' / 'RepoLauncher.swift').read_text()
(out / 'Discovery.swift').write_text('import Foundation\n' + source[source.index('struct Repository:'):source.index('struct OwnerProfile:')])
(out / 'Owner.swift').write_text('import Foundation\n' + source[source.index('struct OwnerProfile:'):source.index('actor OwnerCache {')])
(out / 'OwnerOrder.swift').write_text('import Foundation\n' + source[source.index('enum OwnerOrdering {'):source.index('@MainActor final class OwnerOrderPreferences:')])
(out / 'PinPlacement.swift').write_text('import Foundation\nimport Combine\n' + source[source.index('struct Repository:'):source.index('struct OwnerProfile:')] + source[source.index('@MainActor final class RepositoryUsageStore:'):source.index('@MainActor final class Library:')])
source = (repo / 'Sources' / 'Notifications.swift').read_text()
(out / 'Inbox.swift').write_text(source[:source.index('@MainActor final class Inbox:')])
source = (repo / 'Sources' / 'Activity.swift').read_text()
(out / 'Activity.swift').write_text(source[:source.index('@MainActor final class ActivityFeed:')])
source = (repo / 'Sources' / 'Stream.swift').read_text()
(out / 'StreamModel.swift').write_text('import Foundation\n' + source[source.index('struct StreamEvent:'):source.index('// MARK: - macOS Keychain-backed API keys')])
source = (repo / 'Sources' / 'Agenda.swift').read_text()
(out / 'Agenda.swift').write_text('import Foundation\n' + source[source.index('struct AgendaProject:'):source.index('enum AgendaFailure:')])
(out / 'AgendaAPI.swift').write_text('import Foundation\nimport AppKit\nenum GitHubInbox { static let executable: String? = nil }\n' + source[source.index('struct AgendaProject:'):source.index('@MainActor final class Agenda:')])
PY
# Build the platform-neutral calendar model independently of AppKit/SwiftUI,
# so malformed and timezone-sensitive calendar data is checked in CI.
python3 - "$repo_dir/Sources/CalendarReminders.swift" "$check_dir/CalendarModel.swift" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
model = source[source.index('struct CalendarDayEntry:'):source.index('@MainActor final class CalendarReminderCoordinator:')]
# The local loader checks use temporary folders and a stubbed external executable.
Path(sys.argv[2]).write_text('import Foundation\nenum GitHubInbox { static let executable: String? = nil }\n' + model)
PY
xcrun swiftc -parse-as-library "$check_dir/CalendarModel.swift" "$repo_dir/tests/CalendarDayChecks.swift" -o "$check_dir/calendar-day-checks"
"$check_dir/calendar-day-checks"

xcrun swiftc -parse-as-library "$check_dir/Owner.swift" "$check_dir/Inbox.swift" "$repo_dir/tests/InboxChecks.swift" -o "$check_dir/checks" -framework AppKit
"$check_dir/checks"

xcrun swiftc -parse-as-library "$check_dir/Activity.swift" "$repo_dir/tests/ActivityChecks.swift" -o "$check_dir/activity-checks" -framework AppKit -framework SwiftUI
"$check_dir/activity-checks"

xcrun swiftc -parse-as-library "$check_dir/StreamModel.swift" "$repo_dir/tests/StreamChecks.swift" -o "$check_dir/stream-checks"
"$check_dir/stream-checks"

xcrun swiftc -parse-as-library "$check_dir/Discovery.swift" "$repo_dir/Sources/RepositoryRename.swift" "$repo_dir/tests/DiscoveryChecks.swift" -o "$check_dir/discovery-checks"
"$check_dir/discovery-checks"

xcrun swiftc -parse-as-library "$check_dir/OwnerOrder.swift" "$repo_dir/tests/OwnerOrderChecks.swift" -o "$check_dir/owner-order-checks"
"$check_dir/owner-order-checks"

xcrun swiftc -parse-as-library "$check_dir/Agenda.swift" "$repo_dir/tests/AgendaChecks.swift" -o "$check_dir/agenda-checks"
"$check_dir/agenda-checks"

xcrun swiftc -parse-as-library "$check_dir/PinPlacement.swift" "$repo_dir/Sources/RepositoryRename.swift" "$repo_dir/tests/PinPlacementChecks.swift" -o "$check_dir/pin-placement-checks"
"$check_dir/pin-placement-checks"

xcrun swiftc -parse-as-library "$check_dir/AgendaAPI.swift" "$repo_dir/tests/AgendaWriteChecks.swift" -o "$check_dir/agenda-api-checks" -framework AppKit
"$check_dir/agenda-api-checks"

# Guard the Studio Turbo Mode button and explicit Terminal authorization path.
python3 - "$repo_dir/Sources/RepoLauncher.swift" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
assert 'Button(action: launchTurboMode)' in source
assert '.accessibilityLabel("Turbo Mode")' in source
launch = source.split('private func launchTurboMode() {', 1)[1].split('private func tab(', 1)[0]
assert 'GitHub/windsorUwU/studio/macos/turbo-mode/turbo-mode.py' in launch
assert 'isReadableFile(atPath: helper.path)' in launch
assert '/usr/bin/sudo python3 ' in launch
assert 'NSAppleScript' in launch and 'do script' in launch
assert 'scriptError != nil' in launch
print("Studio Turbo Mode launcher wiring checks passed")
PY
