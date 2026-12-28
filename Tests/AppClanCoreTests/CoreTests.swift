import XCTest
@testable import AppClanCore

final class CoreTests: XCTestCase {
    let screen = CGRect(x: 0, y: 33, width: 1512, height: 900)

    func testFlipIsItsOwnInverse() {
        let r = CGRect(x: 10, y: 50, width: 300, height: 200)
        XCTAssertEqual(Layout.flip(r, primaryHeight: 982), CGRect(x: 10, y: 732, width: 300, height: 200))
        XCTAssertEqual(Layout.flip(Layout.flip(r, primaryHeight: 982), primaryHeight: 982), r)
    }

    func testBarAndWindowFormOneRectangle() {
        let w = CGRect(x: 400, y: 100, width: 900, height: 700)
        let bar = Layout.bar(beside: w)
        XCTAssertEqual(bar.maxX, w.minX)
        XCTAssertEqual(bar.minY, w.minY)
        XCTAssertEqual(bar.maxY, w.maxY)
    }

    func testMaximizedGroupFillsScreen() {
        let w = Layout.fit(screen, in: screen)
        XCTAssertEqual(Layout.bar(beside: w).union(w), screen)
    }

    func testFitKeepsWindowThatAlreadyFits() {
        let w = CGRect(x: 400, y: 100, width: 900, height: 700)
        XCTAssertEqual(Layout.fit(w, in: screen), w)
    }

    func testFitWorksOnScreenLeftOfPrimary() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let r = Layout.fit(CGRect(x: -1920, y: 0, width: 800, height: 600), in: left)
        XCTAssertEqual(r.minX, -1920 + Layout.barWidth)
        XCTAssertEqual(r.width, 800)
    }

    func testDroppedWindowStaysPartlyOffScreenWithinReach() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 949), size = CGSize(width: 1100, height: 700)
        func drop(_ x: CGFloat, _ y: CGFloat) -> CGPoint { Layout.reachable(CGRect(origin: CGPoint(x: x, y: y), size: size), in: s).origin }
        for p in [CGPoint(x: -600, y: 200), CGPoint(x: 1300, y: 200), CGPoint(x: 20, y: 700)] { XCTAssertEqual(drop(p.x, p.y), p) }
        XCTAssertEqual(drop(200, -40).y, 33)
        for p in [drop(-5000, 9000), drop(5000, 9000)] {
            let w = CGRect(origin: p, size: size), seen = Layout.bar(beside: w).union(w).intersection(s)
            XCTAssertEqual(seen.size, CGSize(width: Layout.grip, height: Layout.grip))
        }
    }

    func testDroppedWindowComesToRestOnWholePoints() {
        let upper = CGRect(x: -195, y: -1050, width: 1920, height: 1050), size = CGSize(width: 1195, height: 816)
        let r = Layout.reachable(CGRect(origin: CGPoint(x: -48.4, y: -989.7), size: size), in: upper)
        XCTAssertEqual(r, CGRect(origin: CGPoint(x: -48, y: -990), size: size))
        XCTAssertEqual(Layout.reachable(r, in: upper), r)
    }

    func testOnlyZoomedOrTiledWindowsMakeRoomForTheList() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 949), size = CGSize(width: 1100, height: 700)
        XCTAssertFalse(Layout.needsRoom(CGRect(origin: CGPoint(x: 5, y: 100), size: size), before: size, in: s))
        XCTAssertFalse(Layout.needsRoom(CGRect(x: -300, y: 100, width: 1000, height: 700), before: size, in: s))
        XCTAssertTrue(Layout.needsRoom(CGRect(x: 0, y: 33, width: 756, height: 949), before: size, in: s))
        XCTAssertTrue(Layout.needsRoom(s, before: s.size, in: s))
    }

    func testInitialWindowFits() {
        let w = Layout.initialWindow(in: screen)
        XCTAssertEqual(Layout.fit(w, in: screen), w)
    }

    func testSmallMemberDoesNotShrinkGroup() {
        let group = CGSize(width: 1100, height: 760), small = CGSize(width: 674, height: 408)
        let moved = CGRect(origin: CGPoint(x: 50, y: 60), size: small)
        XCTAssertEqual(Layout.groupFrame(group, before: small, after: moved, byUser: false),
                       CGRect(origin: moved.origin, size: group))
        let grown = CGRect(x: 50, y: 60, width: 900, height: 408)
        XCTAssertEqual(Layout.groupFrame(group, before: small, after: grown, byUser: false).size, group)
        // Only the side the user changed counts.
        XCTAssertEqual(Layout.groupFrame(group, before: small, after: grown, byUser: true).size, CGSize(width: 900, height: 760))
    }

    func testTabsAndWindowFormOneRectangle() {
        for side in ListSide.allCases {
            let w = CGRect(x: 400, y: 100, width: 900, height: 700)
            let bar = Layout.bar(beside: w, side), group = Layout.group(around: w, side)
            XCTAssertTrue(bar.intersection(w).isEmpty)
            XCTAssertEqual(bar.width * bar.height + w.width * w.height, group.width * group.height)
            XCTAssertEqual(Layout.window(in: group, side), w) // there and back
        }
        XCTAssertEqual(Layout.bar(beside: CGRect(x: 400, y: 100, width: 900, height: 700), .top), CGRect(x: 400, y: 64, width: 900, height: 36))
    }

    func testChangingSidesKeepsTheOutline() {
        let left = CGRect(x: 400, y: 100, width: 900, height: 700), group = Layout.group(around: left, .left)
        let top = Layout.window(in: group, .top)
        XCTAssertEqual(Layout.group(around: top, .top), group)
        XCTAssertEqual(top, CGRect(x: 348, y: 136, width: 952, height: 664))
        XCTAssertEqual(Layout.window(in: Layout.group(around: top, .top), .left), left)
    }

    func testTabsStayOnScreen() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 949), size = CGSize(width: 1100, height: 700)
        let full = Layout.fit(s, in: s, .top)
        XCTAssertEqual(Layout.group(around: full, .top), s)
        XCTAssertEqual(Layout.fit(full, in: s, .top), full)
        // Dragged against the menu bar: the tabs come to rest below it.
        XCTAssertEqual(Layout.reachable(CGRect(origin: CGPoint(x: 100, y: 33), size: size), in: s, .top).origin, CGPoint(x: 100, y: 69))
        XCTAssertEqual(Layout.besideList(CGRect(origin: CGPoint(x: -50, y: 33), size: size), in: s, .top), CGRect(x: -50, y: 69, width: 1100, height: 664))
        func drop(_ x: CGFloat, _ y: CGFloat) -> CGPoint { Layout.reachable(CGRect(origin: CGPoint(x: x, y: y), size: size), in: s, .top).origin }
        for p in [CGPoint(x: -600, y: 200), CGPoint(x: 1300, y: 200), CGPoint(x: 20, y: 700)] { XCTAssertEqual(drop(p.x, p.y), p) }
        for p in [drop(-5000, 9000), drop(5000, 9000)] {
            XCTAssertEqual(Layout.group(around: CGRect(origin: p, size: size), .top).intersection(s).size, CGSize(width: Layout.grip, height: Layout.grip))
        }
    }

    func testZoomedWindowMakesRoomForTheTabs() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 908), size = CGSize(width: 1100, height: 700)
        XCTAssertTrue(Layout.fills(s, s, .top))
        XCTAssertTrue(Layout.fills(s.insetBy(dx: 8, dy: 8), s, .top)) // tiled with margins
        XCTAssertFalse(Layout.fills(Layout.fit(s, in: s, .top), s, .top)) // the group at its largest
        XCTAssertEqual(Layout.besideList(s, in: s, .top), Layout.fit(s, in: s, .top))
        XCTAssertFalse(Layout.needsRoom(CGRect(origin: CGPoint(x: 5, y: 33), size: size), before: size, in: s, .top)) // only moved
        XCTAssertTrue(Layout.needsRoom(CGRect(x: 756, y: 33, width: 756, height: 908), before: size, in: s, .top))
        let small = CGRect(x: 239, y: 157, width: 1000, height: 720)
        XCTAssertEqual(Layout.besideList(small, in: s, .top), small)
    }

    func testNewGroupsWithTabs() {
        let first = Layout.initialWindow(in: screen, .top)
        XCTAssertEqual(Layout.fit(first, in: screen, .top), first)
        XCTAssertEqual(Layout.group(around: first, .top).midY, screen.midY)
        var taken = [first]
        for _ in 0..<12 {
            let r = Layout.cascade(from: taken.last!, in: screen, avoiding: taken, .top)
            XCTAssertEqual(Layout.fit(r, in: screen, .top), r)
            XCTAssertFalse(taken.contains { $0.origin == r.origin })
            taken.append(r)
        }
    }

    func testTabsShareTheRoom() {
        XCTAssertEqual(TabRow(count: 0, room: 500).visible, 0)
        let few = TabRow(count: 3, room: 900)
        XCTAssertEqual(few.width, TabRow.widest)
        XCTAssertEqual(few.visible, 604) // as wide as the tabs, so that what follows is next to them
        let many = TabRow(count: 8, room: 900)
        XCTAssertEqual(many.width, 110)
        XCTAssertTrue(many.showsTitles)
        XCTAssertLessThanOrEqual(many.visible, 900)
        let crowded = TabRow(count: 16, room: 900)
        XCTAssertFalse(crowded.showsTitles)
        XCTAssertLessThanOrEqual(crowded.visible, 900)
        let scrolled = TabRow(count: 40, room: 900)
        XCTAssertEqual(scrolled.width, TabRow.narrowest)
        XCTAssertEqual(scrolled.visible, 900)
        XCTAssertEqual(TabRow(count: 5, room: -20).visible, TabRow.narrowest) // hardly any room at all
    }

    func testMix() {
        let a = CGRect(x: 0, y: 0, width: 100, height: 100), b = CGRect(x: 10, y: 20, width: 200, height: 50)
        XCTAssertEqual(Layout.mix(a, b, 0), a)
        XCTAssertEqual(Layout.mix(a, b, 1), b)
    }

    func testMembers() {
        var s = ClanState()
        for id in ["a", "b", "c"] { XCTAssertTrue(s.add(Member(bundleID: id, name: id, path: "/\(id)"))) }
        XCTAssertFalse(s.add(Member(bundleID: "a", name: "x", path: "/x")))
        s.move("c", by: -1); XCTAssertEqual(s.members.map(\.id), ["a", "c", "b"])
        s.move("a", by: -1); XCTAssertEqual(s.members.map(\.id), ["a", "c", "b"])
        s.move("b", by: 5); XCTAssertEqual(s.members.map(\.id), ["a", "c", "b"])
        s.remove("c"); XCTAssertEqual(s.members.map(\.id), ["a", "b"])
    }

    func testParkedWindowShowsOnlyAPointAndStaysOffOtherScreens() {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), size = CGSize(width: 1162, height: 715)
        for other in [CGRect(x: -195, y: -1080, width: 1920, height: 1080), CGRect(x: 1512, y: 0, width: 1920, height: 1080),
                      CGRect(x: -1920, y: 200, width: 1920, height: 1080), CGRect(x: 0, y: 982, width: 1920, height: 1080)] {
            for home in [laptop, other] {
                let window = CGRect(origin: CGPoint(x: home.minX + 100, y: home.minY + 60), size: size)
                let parked = CGRect(origin: Layout.parking(window, screens: [laptop, other]), size: size)
                let seen = [laptop, other].map { $0.intersection(parked) }.filter { !$0.isEmpty }
                XCTAssertEqual(seen.map(\.size), [CGSize(width: 1, height: 1)])
            }
        }
    }

    func testWindowIsParkedOnItsOwnScreenWhereThereIsRoom() {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), above = CGRect(x: -195, y: -1080, width: 1920, height: 1080)
        let window = CGRect(x: 100, y: 100, width: 1162, height: 715)
        XCTAssertEqual(Layout.parking(window, screens: [laptop, above]), CGPoint(x: 1511, y: 981))
        XCTAssertEqual(Layout.parking(window.offsetBy(dx: 0, dy: -1000), screens: [laptop, above]), CGPoint(x: 1724, y: -1))
        // Below the laptop is another screen: only that one has room underneath.
        let below = CGRect(x: 0, y: 982, width: 1920, height: 1080)
        XCTAssertEqual(Layout.parking(window, screens: [laptop, below]), CGPoint(x: 1919, y: 2061))
    }

    func testWindowBetweenDisplaysGoesOnUntilItsAppAgreesWithMacOS() {
        typealias Screens = [(frame: CGRect, scale: CGFloat)]
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), above = CGRect(x: -195, y: -1080, width: 1920, height: 1080)
        let size = CGSize(width: 1046, height: 708)
        func most(_ r: CGRect, _ screens: Screens, pixels: Bool) -> CGRect {
            func part(_ s: (frame: CGRect, scale: CGFloat)) -> CGFloat {
                let i = s.frame.intersection(r)
                return i.isNull ? 0 : i.width * i.height * (pixels ? s.scale * s.scale : 1)
            }
            return screens.max { part($0) < part($1) }!.frame
        }
        let both: Screens = [(laptop, 2), (above, 1)]
        // As measured: shown above, but the app counted it to the laptop.
        XCTAssertEqual(Layout.agreed(CGRect(origin: CGPoint(x: 1084, y: -304), size: size), screens: both).origin, CGPoint(x: 1084, y: -532))
        for other in [above, CGRect(x: 1512, y: 0, width: 1920, height: 1080), CGRect(x: -1920, y: 200, width: 1920, height: 1080),
                      CGRect(x: 0, y: 982, width: 1920, height: 1080)] {
            let screens: Screens = [(laptop, 2), (other, 1)]
            for x in stride(from: laptop.union(other).minX, to: laptop.union(other).maxX, by: 97) {
                for y in stride(from: laptop.union(other).minY, to: laptop.union(other).maxY, by: 83) {
                    let w = CGRect(origin: CGPoint(x: x, y: y), size: size), r = Layout.agreed(w, screens: screens)
                    let shown = most(w, screens, pixels: false)
                    XCTAssertEqual(most(r, screens, pixels: false), shown)
                    XCTAssertEqual(most(r, screens, pixels: true), shown)
                    if most(w, screens, pixels: true) == shown { XCTAssertEqual(r, w) }
                    XCTAssertEqual(Layout.agreed(w, screens: [(laptop, 1), (other, 1)]), w) // the same kind of display
                }
            }
        }
        XCTAssertEqual(Layout.agreed(laptop, screens: []), laptop)
    }

    func testCascadeStaysOnScreenAndAvoidsOtherGroups() {
        var taken = [CGRect(x: 237, y: 142, width: 1000, height: 720)]
        for _ in 0..<12 {
            let r = Layout.cascade(from: taken.last!, in: screen, avoiding: taken)
            XCTAssertEqual(Layout.fit(r, in: screen), r)
            XCTAssertFalse(taken.contains { $0.origin == r.origin })
            taken.append(r)
        }
        let full = Layout.fit(screen, in: screen)
        XCTAssertNotEqual(Layout.cascade(from: full, in: screen, avoiding: [full]), full)
    }

    func testTitle() {
        var s = ClanState()
        XCTAssertEqual(s.title, "Empty group")
        for id in ["a", "b", "c"] { s.add(Member(bundleID: id, name: id, path: "/")) }
        XCTAssertEqual(s.title, "a, b, c")
        s.add(Member(bundleID: "d", name: "d", path: "/"))
        XCTAssertEqual(s.title, "a, b, c +1")
    }

    func testSearchIgnoresCaseAndAccents() {
        XCTAssertEqual(Search.fold("Đồ Án ＡＢ"), "do an ab")
        XCTAssertNotNil(Search.score("do an", names: ["Đồ án tốt nghiệp"]))
        XCTAssertNotNil(Search.score("đồ", names: ["do an"]))
        XCTAssertNil(Search.score("mail x", names: ["Mail"]))
        XCTAssertEqual(Search.score("  ", names: ["Mail"]), 0)
        XCTAssertEqual(Search.score("mail công việc", names: ["Inbox", "Mail"], more: ["Công việc"]), 4)
    }

    func testBestSearchResultComesFirst() {
        let all = ["Gmail", "Work Mail", "Mail", "Notes", "Mailbox"]
        XCTAssertEqual(Search.rank(all) { Search.score("mail", names: [$0]) }, ["Mail", "Mailbox", "Work Mail", "Gmail"])
        XCTAssertEqual(Search.rank(all) { Search.score("", names: [$0]) }, all)
    }

    func testAddingNewWindowsIsKeptPerApp() throws {
        var s = ClanState()
        s.add(Member(bundleID: "a", name: "A", path: "/a"))
        s.add(Member(bundleID: "a", name: "A", path: "/a", key: "2"))
        XCTAssertFalse(s.addsWindows(of: "a"))
        s.setAddsWindows(true, of: "a")
        s = try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s))
        XCTAssertTrue(s.addsWindows(of: "a"))
        s.remove("a")
        XCTAssertTrue(s.addsWindows(of: "a")) // the app still has an icon
        s.remove("2")
        XCTAssertFalse(s.addsWindows(of: "a"))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(s), as: UTF8.self).contains("growing"))
    }

    func testMovedOrResized() {
        let f = CGRect(x: 100, y: 100, width: 400, height: 300)
        XCTAssertFalse(Layout.isMoved(f, from: f))
        XCTAssertTrue(Layout.isMoved(f.offsetBy(dx: -50, dy: 0), from: f))
        XCTAssertFalse(Layout.isMoved(CGRect(x: 50, y: 100, width: 450, height: 300), from: f)) // left edge
        XCTAssertFalse(Layout.isMoved(CGRect(x: 50, y: 60, width: 450, height: 340), from: f)) // upper left corner
        XCTAssertTrue(Layout.isMoved(CGRect(x: 20, y: 130, width: 300, height: 200), from: f)) // left its tiled place
    }

    func testShortTitle() {
        XCTAssertEqual(WindowTitle.short("main.swift — app_clan", app: "Visual Studio Code"), "app_clan")
        XCTAssertEqual(WindowTitle.short("main.swift — app_clan — Visual Studio Code", app: "Visual Studio Code"), "app_clan")
        XCTAssertEqual(WindowTitle.short("app_clan", app: "Visual Studio Code"), "app_clan")
        XCTAssertEqual(WindowTitle.short("Inbox - Mail - Google Chrome - Work", app: "Google Chrome"), "Inbox - Mail")
        XCTAssertEqual(WindowTitle.short("Zalo", app: "Zalo"), "Zalo")
        XCTAssertEqual(WindowTitle.short("", app: "Zalo"), "")
    }

    func testMatchingWindowsByTitle() {
        let app = "Visual Studio Code"
        // Another file is open in "a"; the exact title still goes first.
        XCTAssertEqual(WindowTitle.match(["x — a", "y — b"], to: ["y — b", "z — a"], app: app), [1, 0])
        XCTAssertEqual(WindowTitle.match(["x — a", "y — a"], to: ["y — a", "z — a"], app: app), [1, 0])
        XCTAssertEqual(WindowTitle.match(["a", "a", nil, ""], to: ["a", ""], app: app), [0, nil, nil, nil])
        XCTAssertEqual(WindowTitle.match(["x — a"], to: ["x — c"], app: app), [nil])
    }

    func testSeveralWindowsOfOneApp() throws {
        var s = ClanState()
        XCTAssertTrue(s.add(Member(bundleID: "code", name: "Code", path: "/")))
        XCTAssertTrue(s.add(Member(bundleID: "code", name: "Code", path: "/", key: "2", title: "b")))
        XCTAssertFalse(s.add(Member(bundleID: "code", name: "Code", path: "/", key: "2")))
        XCTAssertEqual(s.members(of: "code").map(\.id), ["code", "2"])
        XCTAssertEqual(s.title, "Code")
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)), s)
        s.remove("code")
        XCTAssertEqual(s.members.map(\.title), ["b"])
    }

    func testRename() throws {
        var s = ClanState()
        for id in ["a", "b"] { s.add(Member(bundleID: id, name: id, path: "/")) }
        s.rename("a", to: "  Công việc \n")
        s.rename("missing", to: "x")
        XCTAssertEqual(s.members.map(\.customName), ["Công việc", nil])
        XCTAssertEqual(s.title, "Công việc, b")
        s.setTitle("window", of: "a") // the window's title changes on its own
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)).members[0].customName, "Công việc")
        s.rename("a", to: "  ")
        XCTAssertNil(s.members[0].customName)
    }

    func testGroupNameAndColor() throws {
        var s = ClanState()
        s.rename(to: " Work\n")
        XCTAssertEqual(s.title, "Work") // also while it is empty
        s.add(Member(bundleID: "a", name: "A", path: "/"))
        s.tint = .green
        XCTAssertEqual(s.title, "Work")
        let read = try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(read, s)
        XCTAssertEqual(read.tint, .green)
        s.rename(to: "  ")
        s.tint = nil
        XCTAssertNil(s.name)
        XCTAssertEqual(s.title, "A")
    }

    func testListPosition() throws {
        XCTAssertEqual(ClanState().side, .left)
        var s = ClanState(side: .top)
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)).side, .top)
        s.side = .left
        XCTAssertEqual(try JSONEncoder().encode(s), try JSONEncoder().encode(ClanState())) // nothing new for older versions
    }

    func testUnknownValuesDoNotSpoilTheFile() throws {
        let s = try JSONDecoder().decode(ClanState.self, from: Data(#"{"color":"teal","members":[],"name":"x","position":"right"}"#.utf8))
        XCTAssertNil(s.tint)
        XCTAssertEqual(s.side, .left)
        XCTAssertEqual(s.title, "x")
    }

    func testNextAndPreviousGoRoundAndSkip() {
        var s = ClanState()
        XCTAssertNil(s.neighbour(of: nil, forward: true) { _ in true })
        for id in ["a", "b", "c", "d"] { s.add(Member(bundleID: id, name: id, path: "/")) }
        func go(_ id: String?, _ forward: Bool, skip: Set<String> = []) -> String? {
            s.neighbour(of: id, forward: forward) { !skip.contains($0.id) }?.id
        }
        XCTAssertEqual(go("a", true), "b")
        XCTAssertEqual(go("d", true), "a")
        XCTAssertEqual(go("a", false), "d")
        XCTAssertEqual(go("c", false), "b")
        XCTAssertEqual(go("a", true, skip: ["b", "c"]), "d")
        XCTAssertEqual(go("c", true, skip: ["d", "a"]), "b")
        XCTAssertEqual(go("d", false, skip: ["c"]), "b")
        XCTAssertEqual(go(nil, true, skip: ["a"]), "b")
        XCTAssertEqual(go(nil, false), "d")
        XCTAssertEqual(go("gone", true), "a")
        XCTAssertEqual(go("b", true, skip: ["a", "c", "d"]), "b") // the only one
        XCTAssertNil(go("a", true, skip: ["a", "b", "c", "d"]))
    }

    func testShortcuts() {
        var s = Shortcuts()
        let tab = Shortcut(key: 48, modifiers: 0x1800) // ⌃⌥Tab
        XCTAssertEqual(s[.next], tab)
        XCTAssertEqual(s[.previous], Shortcut(key: 48, modifiers: 0x1A00))
        XCTAssertEqual(s[.app(0)], Shortcut(key: 18, modifiers: 0x1800))
        XCTAssertEqual(Set(Shortcuts.Action.allCases.compactMap { s[$0] }).count, 12) // each its own
        let f5 = Shortcut(key: 96, modifiers: 0)
        s[.next] = f5
        s[.app(8)] = nil
        XCTAssertEqual(s.changes, ["next": [96, 0], "app9": []])
        let read = Shortcuts(changes: s.changes)
        XCTAssertEqual(read[.next], f5)
        XCTAssertNil(read[.app(8)])
        XCTAssertEqual(read.action(for: f5), .next)
        XCTAssertNil(read.action(for: tab))
        s[.next] = tab // the standard one again: nothing to store
        XCTAssertEqual(s.changes, ["app9": []])
        XCTAssertTrue(f5.isAllowed)
        XCTAssertFalse(Shortcut(key: 0, modifiers: 0x200).isAllowed) // ⇧A
        XCTAssertTrue(Shortcut(key: 0, modifiers: 0x300).isAllowed) // ⇧⌘A
    }

    func testFileFromBeforeSeveralGroupsIsOpen() throws {
        let old = Data(#"{"frame":[[1,2],[3,4]],"members":[{"bundleID":"a","name":"A","path":"/A.app"}]}"#.utf8)
        var s = try JSONDecoder().decode(ClanState.self, from: old)
        XCTAssertFalse(s.isClosed)
        XCTAssertNil(s.name)
        XCTAssertNil(s.tint)
        XCTAssertEqual(s.side, .left)
        XCTAssertEqual(s.members.map(\.id), ["a"])
        s.isClosed = true
        XCTAssertTrue(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)).isClosed)
    }

    func testOneFilePerGroup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        func names() -> [String] { ClanStore.all(in: dir).map(\.url.lastPathComponent) }
        let first = ClanStore.next(in: dir, besides: [])
        XCTAssertEqual(first.url.lastPathComponent, "clan.json")
        let second = ClanStore.next(in: dir, besides: [first]) // the first is not saved yet
        XCTAssertEqual(second.url.lastPathComponent, "clan-2.json")
        try second.save(ClanState())
        try first.save(ClanState())
        try ClanStore(url: dir.appendingPathComponent("clan-10.json")).save(ClanState())
        try Data().write(to: dir.appendingPathComponent("clan-old.json"))
        XCTAssertEqual(names(), ["clan.json", "clan-2.json", "clan-10.json"])
        try first.delete()
        try first.delete() // already gone
        XCTAssertEqual(names(), ["clan-2.json", "clan-10.json"])
        XCTAssertEqual(ClanStore.next(in: dir, besides: []).url.lastPathComponent, "clan-11.json")
    }

    func testMissionControlStrip() {
        let real = CGRect(x: 300, y: 250, width: 700, height: 532)
        XCTAssertTrue(Layout.isScaledDown(CGRect(x: 201, y: 646, width: 263, height: 200), from: real))
        XCTAssertFalse(Layout.isScaledDown(real.offsetBy(dx: 50, dy: 0), from: real)) // moved
        XCTAssertFalse(Layout.isScaledDown(CGRect(x: 300, y: 250, width: 400, height: 532), from: real)) // resized
        XCTAssertFalse(Layout.isScaledDown(.zero, from: real))
        let screen = CGRect(x: 0, y: 30, width: 1500, height: 900)
        let thumb = CGRect(x: 200, y: 300, width: 260, height: 200)
        let few = Layout.strip(beside: thumb, count: 3, in: screen)
        XCTAssertEqual(few.icon, 28)
        XCTAssertEqual(few.frame.maxX, thumb.minX)
        XCTAssertEqual(few.frame.midY, thumb.midY)
        let many = Layout.strip(beside: thumb, count: 9, in: screen)
        XCTAssertLessThan(many.icon, 28)
        XCTAssertLessThanOrEqual(many.frame.height, thumb.height)
        let edge = Layout.strip(beside: CGRect(x: 5, y: 40, width: 90, height: 60), count: 20, in: screen)
        XCTAssertTrue(screen.contains(edge.frame))
        XCTAssertEqual(edge.icon, 14)
    }

    func testListStaysOnScreenBesideZoomedWindow() {
        let screen = CGRect(x: 0, y: 33, width: 1512, height: 908)
        XCTAssertTrue(Layout.fills(screen, screen))
        XCTAssertTrue(Layout.fills(screen.insetBy(dx: 8, dy: 8), screen)) // tiled with margins
        XCTAssertFalse(Layout.fills(Layout.fit(screen, in: screen), screen)) // the group at its largest
        XCTAssertFalse(Layout.fills(CGRect(x: 0, y: 33, width: 1512, height: 600), screen))
        // The shell is where it will be once the window has made room, so it does not move then.
        XCTAssertEqual(Layout.besideList(screen, in: screen), Layout.fit(screen, in: screen))
        XCTAssertEqual(Layout.bar(beside: Layout.besideList(screen, in: screen)).minX, screen.minX)
        let small = CGRect(x: 239, y: 157, width: 1000, height: 720)
        XCTAssertEqual(Layout.besideList(small, in: screen), small)
    }

    func testHiddenAppsSurviveACrash() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("hidden.json")
        let first = HiddenApps(directory: dir)
        XCTAssertEqual(first.pids, [:])
        try first.insert("a", pid: 1)
        try first.insert("b", pid: 2)
        try first.insert("a", pid: 3) // the app was restarted
        try first.remove("missing")
        let next = HiddenApps(directory: dir)
        XCTAssertEqual(next.pids, ["a": 3, "b": 2])
        XCTAssertTrue(ClanStore.all(in: dir).isEmpty) // not taken for a group
        try next.remove("a")
        try next.remove("b")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(HiddenApps(directory: dir).pids, [:])
    }

    func testStoreRoundTripMissingAndCorrupt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClanStore(url: dir.appendingPathComponent("clan.json"))
        XCTAssertNil(try store.load())
        var s = ClanState()
        s.add(Member(bundleID: "a", name: "A", path: "/A.app"))
        s.frame = CGRect(x: 1, y: 2, width: 3, height: 4)
        try store.save(s)
        XCTAssertEqual(try store.load(), s)
        try Data("{".utf8).write(to: store.url)
        XCTAssertThrowsError(try store.load())
    }
}
