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
        // Vietnamese on purpose: this is what the search has to cope with.
        XCTAssertEqual(Search.fold("Đồ Án ＡＢ"), "do an ab")
        XCTAssertNotNil(Search.score("do an", names: ["Đồ án tốt nghiệp"]))
        XCTAssertNotNil(Search.score("đồ", names: ["do an"]))
        XCTAssertNil(Search.score("mail x", names: ["Mail"]))
        XCTAssertEqual(Search.score("  ", names: ["Mail"]), 0)
        XCTAssertEqual(Search.score("mail café work", names: ["Inbox", "Mail"], more: ["Café work"]), 4)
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
        // A size says nothing about a window, and is another one after every change.
        XCTAssertEqual(WindowTitle.short("photo.png — 1920×1080", app: "Viewer"), "photo.png")
        XCTAssertEqual(WindowTitle.short("me — -zsh — 101×61", app: "Terminal"), "-zsh")
    }

    func testIconsOfOneAppKeepTheirNames() {
        var s = ClanState()
        func add(_ key: String? = nil) { s.add(Member(bundleID: "com.apple.Terminal", name: "Terminal", path: "/", key: key, title: "me — -zsh — 101×61")) }
        func names() -> [String] { s.members.map { $0.label(title: $0.title) } }
        add(); s.add(Member(bundleID: "b", name: "B", path: "/"))
        XCTAssertEqual(names(), ["Terminal", "B"])
        add("2"); add("3")
        XCTAssertEqual(names(), ["Terminal", "B", "Terminal 2", "Terminal 3"])
        XCTAssertNil(s.members[0].number)
        s.move("3", by: -3)
        XCTAssertEqual(names(), ["Terminal 3", "Terminal", "B", "Terminal 2"])
        s.remove("2")
        XCTAssertEqual(names(), ["Terminal 3", "Terminal", "B"])
        add("4") // the number is free again
        XCTAssertEqual(names(), ["Terminal 3", "Terminal", "B", "Terminal 2"])
        s.remove("com.apple.Terminal")
        XCTAssertEqual(names(), ["Terminal 3", "B", "Terminal 2"])
        s.remove("4")
        XCTAssertEqual(names(), ["Terminal", "B"]) // the only one again
        add("5")
        XCTAssertEqual(names(), ["Terminal", "B", "Terminal 2"])
        s.rename("5", to: "Server")
        XCTAssertEqual(names(), ["Terminal", "B", "Server"])
        s.rename("5", to: "")
        XCTAssertEqual(names(), ["Terminal", "B", "Terminal 2"])
    }

    func testNameFromTheTitle() {
        let code = Member(bundleID: "com.microsoft.VSCode", name: "Code", path: "/")
        XCTAssertEqual(code.label(title: "main.swift — app_clan"), "app_clan")
        XCTAssertEqual(code.label(title: "Code"), "Code")
        XCTAssertEqual(code.label(title: nil), "Code")
        XCTAssertNil(WindowTitle.telling("me — npm run dev — 101×61", app: "Terminal", bundleID: "com.apple.Terminal"))
    }

    func testIconsThatGoWithTheirWindow() {
        var s = ClanState()
        s.add(Member(bundleID: "a", name: "A", path: "/"))
        s.add(Member(bundleID: "a", name: "A", path: "/", key: "2"))
        s.add(Member(bundleID: "a", name: "A", path: "/", key: "3", automatic: true))
        XCTAssertEqual(s.members.map { s.goesWithWindow($0.id) }, [false, false, true])
        s.move("3", by: -2)
        XCTAssertEqual(s.members.map(\.id), ["3", "a", "2"])
        XCTAssertEqual(s.members.byHandFirst.map(\.id), ["a", "2", "3"])
        s.move("3", by: 2)
        s.rename("3", to: "Three") // still one that came by itself
        s.rename("2", to: "Two")
        s.setAddsWindows(true, of: "a")
        XCTAssertEqual(s.members.map { s.goesWithWindow($0.id) }, [true, false, true])
        XCTAssertFalse(s.goesWithWindow("none"))
    }

    func testIconForTheNextWindow() {
        func group(_ app: String, _ titles: [String], automatic: Int) -> ClanState {
            var s = ClanState()
            for (i, t) in titles.enumerated() { s.add(Member(bundleID: app, name: "A", path: "/", key: i == 0 ? nil : "\(i + 1)", title: t, automatic: i == automatic)) }
            return s
        }
        // What a terminal's title says may be the same by chance.
        let t = group("com.apple.Terminal", ["me — -zsh — 78×37", "me — -zsh — 157×37"], automatic: 1)
        XCTAssertEqual(t.iconForNextWindow(of: "com.apple.Terminal", title: "me — -zsh — 157×37", lastShown: "2"), "com.apple.Terminal")
        var e = group("e", ["x — one", "y — two", "z — three"], automatic: 1)
        XCTAssertEqual(e.iconForNextWindow(of: "e", title: "q — two", lastShown: "3"), "2")
        XCTAssertEqual(e.iconForNextWindow(of: "e", title: "q — four", lastShown: "3"), "3")
        XCTAssertEqual(e.iconForNextWindow(of: "e", title: "q — four", lastShown: "2"), "e")
        XCTAssertEqual(e.iconForNextWindow(of: "e", title: nil, lastShown: nil), "e")
        XCTAssertNil(e.iconForNextWindow(of: "none", title: "q — two", lastShown: "3"))
        e.move("2", by: -1) // wherever it is in the list
        XCTAssertEqual(e.iconForNextWindow(of: "e", title: "", lastShown: "2"), "e")
    }

    func testIconsOfAnEarlierVersion() throws {
        let store = ClanStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID()).json"))
        defer { try? store.delete() }
        let old = """
        {"growing":["t"],"members":[{"bundleID":"c","key":"9","name":"C","path":"/","customName":"CBT"},{"bundleID":"t","name":"T","path":"/","title":"me — 1×1"},
        {"bundleID":"c","name":"C","path":"/"},{"bundleID":"t","key":"7","name":"T","path":"/","title":"me — 2×2"},{"bundleID":"t","key":"8","name":"T","path":"/","customName":"Mine"}]}
        """
        try Data(old.utf8).write(to: store.url)
        let s = try XCTUnwrap(try store.load())
        XCTAssertEqual(s.members.map(\.number), [2, nil, nil, 2, 3])
        XCTAssertEqual(s.members.map(\.isAutomatic), [false, false, false, true, false])
        try store.save(s)
        XCTAssertEqual(try store.load(), s)
        // The first one has gone since, and another one came: only that one has a number.
        var later = s
        later.remove("t"); later.remove("8")
        later.add(Member(bundleID: "t", name: "T", path: "/", key: "10"))
        XCTAssertEqual(later.members(of: "t").map(\.number), [nil, 2])
        try store.save(later)
        XCTAssertEqual(try store.load(), later)
    }

    func testMatchingWindowsByTitle() {
        let app = "Visual Studio Code"
        // Another file is open in "a"; the exact title still goes first.
        XCTAssertEqual(WindowTitle.match(["x — a", "y — b"], to: ["y — b", "z — a"], app: app), [1, 0])
        XCTAssertEqual(WindowTitle.match(["x — a", "y — a"], to: ["y — a", "z — a"], app: app), [1, 0])
        XCTAssertEqual(WindowTitle.match(["a", "a", nil, ""], to: ["a", ""], app: app), [0, nil, nil, nil])
        XCTAssertEqual(WindowTitle.match(["x — a"], to: ["x — c"], app: app), [nil])
        // The same window in another size goes before one with the same program in it.
        XCTAssertEqual(WindowTitle.match(["me — zsh — 101×61", "src — zsh — 80×24"], to: ["src — zsh — 101×61", "me — zsh — 80×24"], app: "Terminal"), [1, 0])
        XCTAssertEqual(WindowTitle.match(["80×24"], to: ["101×61"], app: "Terminal"), [nil])
        XCTAssertEqual(WindowTitle.match(["a", "a"], to: ["a", "a"], app: app) { icon, window in icon != 0 || window != 0 }, [1, 0])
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
        s.rename("a", to: "  Café work \n")
        s.rename("missing", to: "x")
        XCTAssertEqual(s.members.map(\.customName), ["Café work", nil])
        XCTAssertEqual(s.title, "Café work, b")
        s.setTitle("window", of: "a") // the window's title changes on its own
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)).members[0].customName, "Café work")
        s.rename("a", to: "  ")
        XCTAssertNil(s.members[0].customName)
    }

    func testGroupName() throws {
        var s = ClanState()
        s.rename(to: " Work\n")
        XCTAssertEqual(s.title, "Work") // also while it is empty
        s.add(Member(bundleID: "a", name: "A", path: "/"))
        XCTAssertEqual(s.title, "Work")
        let read = try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(read, s)
        s.rename(to: "  ")
        XCTAssertNil(s.name)
        XCTAssertEqual(s.title, "A")
    }

    func testIconColor() throws {
        var s = ClanState()
        for id in ["a", "b"] { s.add(Member(bundleID: id, name: id, path: "/")) }
        s.setTint(.green, of: "a")
        s.setTint(.red, of: "missing")
        XCTAssertEqual(s.members.map(\.tint), [.green, nil])
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)), s)
        s.setTint(nil, of: "a")
        XCTAssertNil(s.members[0].tint)
    }

    func testColorOfTheGroupGoesToItsIcons() throws {
        let store = ClanStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        defer { try? store.delete() }
        func load(_ color: String) throws -> ClanState? {
            try Data(#"{"color":"\#(color)","members":[{"bundleID":"a","name":"A","path":"/"},{"bundleID":"b","name":"B","path":"/","color":"red"}]}"#.utf8)
                .write(to: store.url)
            return try store.load()
        }
        var s = try XCTUnwrap(load("green"))
        XCTAssertEqual(s.members.map(\.tint), [.green, .red])
        // Once only: a colour taken away does not come back.
        s.setTint(nil, of: "a")
        try store.save(s)
        XCTAssertEqual(try store.load()?.members.map(\.tint), [nil, .red])
        XCTAssertEqual(try load("teal")?.members.map(\.tint), [nil, .red])
    }

    func testNameOfTheGroupLeavesTheTabsTheirTitles() {
        XCTAssertTrue(TabRow.hasRoom(for: 100, count: 3, in: 400))
        XCTAssertFalse(TabRow.hasRoom(for: 100, count: 3, in: 300)) // 66 points for each tab
        XCTAssertFalse(TabRow.hasRoom(for: 100, count: 9, in: 400)) // only icons as it is
        XCTAssertTrue(TabRow.hasRoom(for: 100, count: 0, in: 100))
        XCTAssertFalse(TabRow.hasRoom(for: 100, count: 0, in: 90))
    }

    func testListPosition() throws {
        XCTAssertEqual(ClanState().side, .left)
        var s = ClanState(side: .top)
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)).side, .top)
        s.side = .left
        XCTAssertEqual(try JSONEncoder().encode(s), try JSONEncoder().encode(ClanState())) // nothing new for older versions
    }

    func testUnknownValuesDoNotSpoilTheFile() throws {
        let s = try JSONDecoder().decode(ClanState.self, from: Data(#"{"color":"teal","members":[{"bundleID":"a","name":"A","path":"/","color":"teal"}],"name":"x","position":"right"}"#.utf8))
        XCTAssertNil(s.members[0].tint)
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

    func testParkedWindowsSurviveACrash() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("parked.json")
        func window(_ number: UInt32) -> ParkedWindow {
            ParkedWindow(bundleID: "a", pid: 7, number: number, frame: CGRect(x: 1, y: 2, width: 300, height: 400))
        }
        let first = ParkedWindows(directory: dir)
        XCTAssertEqual(first.all, [:])
        try first.set(nil, for: "missing")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try first.set(window(1), for: "a")
        try first.set(window(2), for: "b")
        try first.set(window(3), for: "a")
        let next = ParkedWindows(directory: dir)
        XCTAssertEqual(next.all, ["a": window(3), "b": window(2)])
        XCTAssertTrue(ClanStore.all(in: dir).isEmpty) // not taken for a group
        try next.set(nil, for: "a")
        try next.set(nil, for: "b")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(ParkedWindows(directory: dir).all, [:])
    }

    func testIsParked() {
        let screens = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: 0, width: 1920, height: 1080)]
        let window = CGRect(x: 100, y: 100, width: 800, height: 600)
        XCTAssertFalse(Layout.isParked(window, screens: screens))
        for w in [window, window.offsetBy(dx: 1500, dy: 0)] {
            XCTAssertTrue(Layout.isParked(CGRect(origin: Layout.parking(w, screens: screens), size: w.size), screens: screens))
        }
        XCTAssertFalse(Layout.isParked(CGRect(x: 1400, y: 900, width: 800, height: 600), screens: screens)) // the user can get hold of it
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

    func testDamagedFileIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = ClanStore(url: dir.appendingPathComponent("clan-2.json"))
        for (content, name) in [("{", "clan-2-damaged.json"), ("", "clan-2-damaged-2.json")] {
            try Data(content.utf8).write(to: store.url)
            XCTAssertEqual(try store.setAside().lastPathComponent, name)
            XCTAssertNil(try store.load()) // out of the way
            XCTAssertTrue(ClanStore.all(in: dir).isEmpty) // not taken for a group
        }
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("clan-2-damaged.json"), encoding: .utf8), "{") // the second has not replaced it
        XCTAssertThrowsError(try store.setAside()) // nothing there
    }

    // MARK: Two members at once

    private let area = CGRect(x: 100, y: 60, width: 1008, height: 700)

    func testTwoWindowsShareTheArea() {
        let f = Fitting(in: area, share: 0.5, stacked: false, room: screen)
        XCTAssertEqual(f.first, CGRect(x: 100, y: 60, width: 500, height: 700))
        XCTAssertEqual(f.second, CGRect(x: 608, y: 60, width: 500, height: 700))
        XCTAssertEqual(Split.divider(in: area, after: f.first, before: f.second, stacked: false), CGRect(x: 600, y: 60, width: 8, height: 700))
        let g = Fitting(in: area, share: 0.25, stacked: true, room: screen)
        XCTAssertEqual(g.first, CGRect(x: 100, y: 60, width: 1008, height: 180)) // no less than that
        XCTAssertEqual(g.second, CGRect(x: 100, y: 248, width: 1008, height: 512))
        // Too small for two: both get the same.
        let small = Fitting(in: CGRect(x: 0, y: 40, width: 208, height: 100), share: 0.9, stacked: false, room: screen)
        XCTAssertEqual([small.first.width, small.second.width], [100, 100])
    }

    /// Asks two windows that take sizes within limits only. Returns how often they were asked.
    private func settle(_ f: inout Fitting, _ one: (CGSize) -> CGSize, _ two: (CGSize) -> CGSize) -> Int {
        for n in 1...10 { if !f.learn(one(f.first.size), two(f.second.size)) { return n } }
        return .max
    }

    func testWindowThatCannotGetSmallKeepsItsSize() {
        var f = Fitting(in: area, share: 0.3, stacked: false, room: screen)
        XCTAssertLessThan(settle(&f, { CGSize(width: max($0.width, 640), height: $0.height) }, { $0 }), 4)
        XCTAssertEqual(f.area, area)
        XCTAssertEqual([f.first.width, f.second.width], [640, 360])
        // Neither can: the area grows, and moves to stay on screen.
        let right = CGRect(x: 500, y: 60, width: 1008, height: 700)
        var g = Fitting(in: right, share: 0.5, stacked: false, room: screen)
        XCTAssertLessThan(settle(&g, { CGSize(width: max($0.width, 640), height: $0.height) }, { CGSize(width: max($0.width, 560), height: $0.height) }), 5)
        XCTAssertEqual([g.first.width, g.second.width], [640, 560])
        XCTAssertEqual(g.area, CGRect(x: 1512 - 1208, y: 60, width: 1208, height: 700))
        XCTAssertEqual(g.second.maxX, g.area.maxX)
    }

    func testWindowOfFixedSizeLeavesTheRestToTheOther() {
        let fixed = CGSize(width: 230, height: 408)
        var f = Fitting(in: area, share: 0.5, stacked: false, room: screen)
        XCTAssertLessThan(settle(&f, { _ in fixed }, { $0 }), 4)
        XCTAssertEqual([f.first.width, f.second.width], [230, 770])
        XCTAssertEqual(f.area, area)
        var g = Fitting(in: area, share: 0.5, stacked: false, room: screen)
        XCTAssertLessThan(settle(&g, { $0 }, { _ in fixed }), 4)
        XCTAssertEqual([g.first.width, g.second.width], [770, 230])
        var both = Fitting(in: area, share: 0.5, stacked: false, room: screen)
        XCTAssertLessThan(settle(&both, { _ in fixed }, { _ in fixed }), 4)
        XCTAssertEqual(both.area, CGRect(x: 100, y: 60, width: 468, height: 700))
    }

    /// A terminal's window goes by whole lines and characters.
    private func terminal(_ line: CGFloat, _ s: CGSize) -> CGSize {
        CGSize(width: (s.width / 7).rounded() * 7, height: 40 + ((s.height - 40) / line).rounded(.down) * line)
    }

    func testBothEndWhereTheTerminalDoes() {
        func check(_ one: (CGSize) -> CGSize, _ two: (CGSize) -> CGSize, _ ends: (CGFloat, CGFloat), stacked: Bool = false, line: UInt = #line) {
            var f = Fitting(in: area, share: 0.5, stacked: stacked, room: screen)
            XCTAssertLessThan(settle(&f, one, two), 5, line: line)
            let a = one(f.first.size), b = two(f.second.size)
            XCTAssertEqual(stacked ? [a.width, b.width] : [a.height, b.height], [ends.0, ends.1], line: line)
            // The place itself stays the same, or the group would shrink a little every time.
            XCTAssertEqual(f.area, area, line: line)
            // What was found out holds wherever the group goes, for the same division.
            let there = area.offsetBy(dx: 30, dy: 20)
            var again = Fitting(in: there, share: 0.5, stacked: stacked, room: screen, known: f)
            XCTAssertEqual([again.first, again.second], [f.first, f.second].map { $0.offsetBy(dx: 30, dy: 20) }, line: line)
            XCTAssertEqual(settle(&again, one, two), 1, line: line)
            XCTAssertEqual(Fitting(in: area, share: 0.6, stacked: stacked, room: screen, known: f).first.maxY, stacked ? 475 : 760, line: line)
        }
        let any = { (s: CGSize) in s }
        check({ self.terminal(19, $0) }, any, (686, 686))
        check(any, { self.terminal(19, $0) }, (686, 686))
        check({ self.terminal(19, $0) }, { self.terminal(19, $0) }, (686, 686))
        // Some never take the last point.
        check({ self.terminal(19, $0) }, { CGSize(width: $0.width, height: $0.height - 1) }, (686, 685))
        check(any, { CGSize(width: $0.width, height: $0.height - 1) }, (700, 699))
        // Lines of two heights do not agree: each comes as near as it can.
        check({ self.terminal(19, $0) }, { self.terminal(23, $0) }, (686, 684))
        // Neither does a window that does not get as short, or has one size only.
        check({ self.terminal(19, $0) }, { CGSize(width: $0.width, height: max($0.height, 695)) }, (686, 700))
        check({ _ in CGSize(width: 230, height: 408) }, any, (408, 700))
        check({ CGSize(width: ($0.width / 9).rounded(.down) * 9, height: $0.height) }, any, (1008, 1008), stacked: true)
        check({ CGSize(width: ($0.width / 13).rounded(.down) * 13, height: $0.height) }, any, (1001, 1001), stacked: true)
    }

    func testWhatTheShorterWindowLeaves() {
        let f = Fitting(in: area, share: 0.5, stacked: false, room: screen), g = Fitting(in: area, share: 0.5, stacked: true, room: screen)
        XCTAssertNil(Split.rest(f.first, f.second, stacked: false))
        XCTAssertNil(Split.rest(g.first, g.second, stacked: true))
        func smaller(_ r: CGRect, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: r.minX, y: r.minY, width: r.width - w, height: r.height - h) }
        XCTAssertEqual(Split.rest(smaller(f.first, 0, 4), f.second, stacked: false), CGRect(x: 100, y: 756, width: 500, height: 4))
        XCTAssertEqual(Split.rest(f.first, smaller(f.second, 90, 300), stacked: false), CGRect(x: 608, y: 460, width: 410, height: 300))
        XCTAssertEqual(Split.rest(smaller(g.first, 7, 0), g.second, stacked: true), CGRect(x: 1101, y: 60, width: 7, height: 346))
        XCTAssertEqual(Split.rest(g.first, smaller(g.second, 7, 11), stacked: true), CGRect(x: 1101, y: 414, width: 7, height: 335))
    }

    func testTallWindowMakesBothTaller() {
        let low = CGRect(x: 100, y: 500, width: 1008, height: 300)
        var f = Fitting(in: low, share: 0.5, stacked: false, room: screen)
        XCTAssertLessThan(settle(&f, { CGSize(width: $0.width, height: max($0.height, 480)) }, { $0 }), 4)
        XCTAssertEqual(f.area, CGRect(x: 100, y: 453, width: 1008, height: 480))
        XCTAssertEqual(f.second.height, 480)
    }

    func testPullingAnEdge() {
        let f = Fitting(in: area, share: 0.5, stacked: false, room: screen)
        func pull(_ first: Bool, _ change: (inout CGRect) -> Void) -> (area: CGRect, share: CGFloat) {
            let old = first ? f.first : f.second
            var now = old
            change(&now)
            return Split.pulled(area, first: first, from: old, to: now, stacked: false)
        }
        // The inner edge divides anew, from either side.
        var r = pull(true) { $0.size.width += 100 }
        XCTAssertEqual(r.area, area)
        XCTAssertEqual(r.share, 0.6, accuracy: 0.001)
        r = pull(false) { $0.origin.x += 100; $0.size.width -= 100 }
        XCTAssertEqual(r.area, area)
        XCTAssertEqual(r.share, 0.6, accuracy: 0.001)
        // An outer edge is the group's; the other window keeps its size.
        r = pull(true) { $0.origin.x -= 100; $0.size.width += 100 }
        XCTAssertEqual(r.area, CGRect(x: 0, y: 60, width: 1108, height: 700))
        XCTAssertEqual(Fitting(in: r.area, share: r.share, stacked: false, room: screen).second, f.second)
        r = pull(false) { $0.size.width += 100; $0.size.height -= 50 }
        XCTAssertEqual(r.area, CGRect(x: 100, y: 60, width: 1108, height: 650))
        XCTAssertEqual(Fitting(in: r.area, share: r.share, stacked: false, room: screen).first.width, f.first.width)
        // Pulled over the other one, which keeps the least.
        r = pull(true) { $0.size.width += 5000 }
        XCTAssertEqual(r.area, area)
        XCTAssertEqual(Fitting(in: r.area, share: r.share, stacked: false, room: screen).second.width, Split.least)
    }

    /// Seen with Termius, never lower than 440 points, above Terminal, whose window goes by lines of 14 points:
    /// asked for 704 it took 707, which is no reason to believe that it cannot get smaller.
    func testRoundingUpIsNotALeastSize() {
        func lines(_ x: CGFloat) -> CGFloat { 147 + ((x - 147) / 14).rounded() * 14 }
        func atLeast(_ least: CGFloat) -> (CGFloat) -> CGFloat { { max($0, least) } }
        func ends(_ area: CGRect, _ share: CGFloat, stacked: Bool = true, _ one: (CGFloat) -> CGFloat, _ two: (CGFloat) -> CGFloat) -> (first: CGRect, second: CGRect, area: CGRect) {
            var f = Fitting(in: area, share: share, stacked: stacked, room: area)
            func take(_ r: CGRect, _ size: (CGFloat) -> CGFloat) -> CGRect {
                CGRect(origin: r.origin, size: stacked ? CGSize(width: r.width, height: size(r.height)) : CGSize(width: size(r.width), height: r.height))
            }
            for _ in 0..<Fitting.tries { if !f.learn(take(f.first, one).size, take(f.second, two).size) { break } }
            return (take(f.first, one), take(f.second, two), f.area)
        }
        let screen = CGRect(x: 52, y: 30, width: 1868, height: 1050)
        let seen = ends(screen, 0.32419547079856975, atLeast(440), lines)
        XCTAssertEqual(seen.first.height, 440)
        XCTAssertEqual(seen.area, screen)
        XCTAssertLessThanOrEqual(seen.second.maxY, screen.maxY)
        XCTAssertGreaterThan(seen.second.maxY, screen.maxY - 15)
        for height in stride(from: CGFloat(900), through: 1100, by: 1) {
            for share in [0.2, 0.32, 0.5, 0.7, 0.85] {
                let area = CGRect(x: 52, y: 30, width: 1868, height: height)
                for r in [ends(area, share, atLeast(440), lines), ends(area, share, lines, atLeast(440)), ends(area, share, atLeast(300), lines)] {
                    XCTAssertEqual(r.area, area, "\(height) \(share)")
                    XCTAssertLessThanOrEqual(r.second.maxY, area.maxY + 1, "\(height) \(share)")
                    XCTAssertGreaterThan(r.second.maxY, area.maxY - 30, "\(height) \(share)")
                    XCTAssertGreaterThanOrEqual(r.second.minY, r.first.maxY, "\(height) \(share)")
                }
            }
        }
        // Seen with the divider: at least 720 points wide, beside a terminal that goes by characters. The group grew to 1952.
        let wide = CGRect(x: 52, y: 33, width: 1460, height: 600)
        for percent in 5...95 {
            let r = ends(wide, CGFloat(percent) / 100, stacked: false, atLeast(720)) { max(20 + (($0 - 20) / 7).rounded() * 7, 200) }
            XCTAssertEqual(r.area, wide, "\(percent)")
            XCTAssertLessThanOrEqual(r.second.maxX, wide.maxX + 1, "\(percent)")
            XCTAssertGreaterThan(r.second.maxX, wide.maxX - 16, "\(percent)")
        }
        // The next drag stops there.
        var f = Fitting(in: wide, share: 0.2, stacked: false, room: wide)
        while f.learn(CGSize(width: max(f.first.width, 720), height: 600), f.second.size) {}
        XCTAssertEqual(f.least.first, 720)
        f = Fitting(in: wide, share: 0.7, stacked: false, room: wide, known: f)
        XCTAssertFalse(f.learn(f.first.size, f.second.size))
        XCTAssertEqual(f.least.first, 720) // still known
        var smaller = Fitting(in: wide, share: 0.4, stacked: false, room: wide, known: f)
        XCTAssertFalse(smaller.learn(smaller.first.size, smaller.second.size))
        XCTAssertEqual(smaller.least.first, 0) // it gets smaller after all
        XCTAssertEqual(Split.share(at: CGPoint(x: 300, y: 100), in: wide, stacked: false, least: f.least) * (wide.width - Split.gap), 720, accuracy: 0.01)
        XCTAssertEqual(Split.share(at: CGPoint(x: 300, y: 100), in: wide, stacked: false, least: (720, 800)), Split.share(at: CGPoint(x: 300, y: 100), in: wide, stacked: false))
        // Really no smaller, if only by a few points: then there is no way but to take more room.
        let both = ends(CGRect(x: 52, y: 30, width: 900, height: 700), 0.5, atLeast(355), atLeast(350))
        XCTAssertEqual([both.first.height, both.second.height, both.area.height], [355, 350, 713])
    }

    func testWhatHappensToOneWindowHappensToBoth() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 908), area = CGRect(x: 200, y: 100, width: 1008, height: 700), whole = Layout.window(in: s, .left)
        let place = Split.Place(area: area, share: 0.5), f = Fitting(in: area, share: 0.5, stacked: false, room: s)
        func follow(_ now: CGRect, first: Bool = true, _ from: Split.Place? = nil, byUser: Bool, zooming: Bool = false) -> Split.Place? {
            let p = from ?? place, g = Fitting(in: p.area, share: p.share, stacked: false, room: s)
            return Split.follow(now, from: first ? g.first : g.second, first: first, stacked: false, p, in: s, .left, byUser: byUser, zooming: zooming)
        }
        // Moved, by hand or by another app.
        for byUser in [true, false] {
            XCTAssertEqual(follow(f.second.offsetBy(dx: 40, dy: -20), first: false, byUser: byUser)?.area, area.offsetBy(dx: 40, dy: -20))
        }
        // Zoomed, and back with the next double click.
        let zoomed = follow(s, byUser: false)
        XCTAssertEqual(zoomed, Split.Place(area: whole, share: 0.5, beforeZoom: area))
        XCTAssertEqual(follow(s, first: false, zoomed, byUser: false), place)
        XCTAssertEqual(follow(s, zoomed, byUser: false, zooming: true), place)
        // To the size of its content: only a double click tells that this is a zoom.
        let content = CGRect(x: 200, y: 100, width: 640, height: 500)
        XCTAssertEqual(follow(content, byUser: false, zooming: true)?.area, whole)
        XCTAssertNil(follow(content, byUser: false))
        // Tiled by macOS, from the menu or at the edge of the screen.
        let half = CGRect(x: 0, y: 33, width: 756, height: 908)
        for byUser in [true, false] {
            XCTAssertEqual(follow(half, first: false, byUser: byUser)?.area, CGRect(x: 52, y: 33, width: 756, height: 908))
        }
        // Pulled at the inner edge.
        var wider = f.first
        wider.size.width += 100
        XCTAssertEqual(follow(wider, byUser: true)?.share ?? 0, 0.6, accuracy: 0.001)
        XCTAssertEqual(follow(wider, byUser: true)?.area, area)
        XCTAssertNil(follow(wider, byUser: false))
    }

    func testDividerDroppedAnywhere() {
        XCTAssertEqual(Split.share(at: CGPoint(x: 604, y: 0), in: area, stacked: false), 0.5)
        XCTAssertEqual(Split.share(at: CGPoint(x: -900, y: 0), in: area, stacked: false), 0.18)
        XCTAssertEqual(Split.share(at: CGPoint(x: 9000, y: 0), in: area, stacked: false), 0.82)
        XCTAssertEqual(Split.share(at: CGPoint(x: 0, y: 410), in: area, stacked: true), 0.5)
    }

    func testRecognizesPlacesMacOSPutsWindowsIn() {
        let s = CGRect(x: 0, y: 33, width: 1512, height: 949)
        for w in [s, s.insetBy(dx: 8, dy: 8), CGRect(x: 0, y: 33, width: 756, height: 949), CGRect(x: 760, y: 41, width: 744, height: 933),
                  CGRect(x: 756, y: 507, width: 756, height: 475), CGRect(x: 0, y: 33, width: 1512, height: 475)] { XCTAssertTrue(Split.isTiled(w, s), "\(w)") }
        for w in [CGRect(x: 100, y: 33, width: 756, height: 949), CGRect(x: 0, y: 33, width: 1000, height: 949), CGRect(x: 400, y: 200, width: 700, height: 500)] {
            XCTAssertFalse(Split.isTiled(w, s), "\(w)")
        }
    }

    /// The list, with `+` between the two of a pair.
    private func list(_ s: ClanState) -> String { s.blocks.map { $0.members.map(\.id).joined(separator: "+") }.joined(separator: " ") }
    private func group(_ ids: String) -> ClanState {
        var s = ClanState()
        for id in ids { s.add(Member(bundleID: "\(id)", name: "\(id)", path: "/\(id).app")) }
        return s
    }

    func testSeveralPairs() throws {
        var s = group("abcdef")
        s.show("a", beside: "a")
        s.show("x", beside: "a")
        s.show("a", beside: "x")
        XCTAssertEqual(list(s), "a b c d e f")
        // The one that was there already goes first, and the other one moves next to it.
        s.show("e", beside: "b")
        s.show("a", beside: "d")
        XCTAssertEqual(list(s), "b+e c d+a f")
        XCTAssertEqual(s.blocks.map(\.start), [0, 2, 3, 5])
        XCTAssertEqual([s.pair(of: "b"), s.pair(of: "a"), s.pair(of: "c")].map { $0?.first }, ["b", "d", nil])
        // Each has its own division.
        s.changePair(of: "e") { $0.share = 0.7; $0.isStacked = true }
        s.changePair(of: "c") { $0.share = 0.1 }
        XCTAssertEqual(s.pair(of: "b")?.isStacked, true)
        XCTAssertEqual(s.pair(of: "d"), Pair("d", "a"))
        s.show("b", beside: "e") // they are already
        XCTAssertEqual(s.pair(of: "b")?.share, 0.7)
        XCTAssertEqual(try JSONDecoder().decode(ClanState.self, from: JSONEncoder().encode(s)), s)
        s.changePair(of: "b") { $0.swap() }
        XCTAssertEqual(list(s), "e+b c d+a f")
        XCTAssertEqual(s.pair(of: "b")!.share, 0.3, accuracy: 0.001)
        // Whoever gets another partner leaves the last one.
        s.show("b", beside: "a")
        XCTAssertEqual(list(s), "e c d a+b f")
        s.show("c", beside: "e")
        s.show("e", beside: "b")
        XCTAssertEqual(list(s), "c d a b+e f")
        s.show("d", beside: "f")
        s.remove("c")
        XCTAssertEqual(list(s), "a b+e f+d")
        s.remove("e")
        XCTAssertEqual(list(s), "a b f+d")
        s.endPair(of: "a")
        s.endPair(of: "d")
        XCTAssertEqual(s, group("abfd"))
    }

    func testPairMovesAsOne() {
        var s = group("abcdef")
        s.show("c", beside: "b")
        s.show("e", beside: "d")
        XCTAssertEqual(list(s), "a b+c d+e f")
        s.move("c", by: -1); XCTAssertEqual(list(s), "b+c a d+e f")
        s.move("b", by: 2); XCTAssertEqual(list(s), "a d+e b+c f")
        s.move("f", by: -1); XCTAssertEqual(list(s), "a d+e f b+c")
        s.move("a", by: 9); XCTAssertEqual(list(s), "d+e f b+c a")
        // A new icon does not come between two.
        s.move("a", behind: "d"); XCTAssertEqual(list(s), "d+e a f b+c")
        s.move("a", behind: "c"); XCTAssertEqual(list(s), "d+e f b+c a")
        s.move("f", behind: "a"); XCTAssertEqual(list(s), "d+e b+c a f")
        s.move("f", behind: "a"); XCTAssertEqual(list(s), "d+e b+c a f")
    }

    func testPairOfAnEarlierVersion() throws {
        let store = ClanStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("pair-\(UUID()).json"))
        defer { try? store.delete() }
        func read(_ pair: String) throws -> ClanState {
            let members = ["a", "b", "c"].map { #"{"bundleID":"\#($0)","name":"\#($0)","path":"/\#($0).app"}"# }.joined(separator: ",")
            try Data(#"{"members":[\#(members)],"frame":[[1,2],[3,4]]\#(pair)}"#.utf8).write(to: store.url)
            return try XCTUnwrap(store.load())
        }
        XCTAssertEqual(list(try read("")), "a b c")
        var s = try read(#","pair":{"first":"c","second":"a","share":0.6,"stacked":true}"#)
        XCTAssertEqual(list(s), "b c+a")
        XCTAssertEqual(s.pair(of: "a")?.share, 0.6)
        XCTAssertEqual(s.pair(of: "a")?.isStacked, true)
        try store.save(s)
        XCTAssertEqual(try store.load(), s)
        s = try read(#","pair":{"first":"c","second":"gone","share":0.6}"#)
        XCTAssertEqual(list(s), "a b c")
        XCTAssertNil(s.pair(of: "c"))
    }

    func testDraggingBlocksAlongTheList() {
        let single = Rearrangement([1, 1, 1, 1], moving: 1)
        XCTAssertEqual([-1, 0.4, 0.6, 1.4, 1.6, 9].map { single.place(at: $0) }, [0, 0, 1, 1, 2, 3])
        XCTAssertEqual(single.starts(to: 3), [0, 3, 1, 2])
        // Past a pair at once, never between the two.
        let past = Rearrangement([1, 2, 1], moving: 0)
        XCTAssertEqual([0, 0.9, 1.1, 2.4, 2.6].map { past.place(at: $0) }, [0, 0, 1, 1, 2])
        XCTAssertEqual(past.starts(to: 1), [2, 0, 3])
        // A pair takes its two places along.
        let pair = Rearrangement([1, 2, 1, 2], moving: 1)
        XCTAssertEqual(pair.starts(to: 1), [0, 1, 3, 4])
        XCTAssertEqual(pair.starts(to: 0), [2, 0, 3, 4])
        XCTAssertEqual(pair.starts(to: 3), [0, 4, 1, 2])
        XCTAssertEqual([0.4, 0.6, 1.4, 1.6, 2.9, 3.1].map { pair.place(at: $0) }, [0, 1, 1, 2, 2, 3])
    }

    /// Two windows of one app, each in a pair of its own, and one of them is closed from the list.
    func testClosingOneOfTwoPairsDoesNotTurnToTheOther() {
        func turn(_ owner: String?, gone: Bool, closing: String?, asks: Bool = false) -> Turn {
            Turn(to: owner, active: "a", mate: "x", isGone: gone, closed: closing, isClosing: closing != nil && !asks)
        }
        // The app turns to its next window before the closed one is gone.
        XCTAssertEqual(turn("b", gone: false, closing: "a"), .wait)
        XCTAssertEqual(turn("b", gone: true, closing: "a"), .goOn)
        // It asks about unsaved work: the user may leave it open and go to the other one, or close it after all.
        XCTAssertEqual(turn("b", gone: false, closing: "a", asks: true), .select("b"))
        XCTAssertEqual(turn("b", gone: true, closing: "a", asks: true), .goOn)
        // The user went there, or closed the window in the app itself.
        XCTAssertEqual(turn("b", gone: false, closing: nil), .select("b"))
        XCTAssertEqual(turn("b", gone: true, closing: nil), .select("b"))
        XCTAssertEqual(turn("b", gone: false, closing: "c"), .select("b"))
        // The other one of the two is of the same app.
        XCTAssertEqual(turn("x", gone: false, closing: nil), .toMate)
        XCTAssertEqual(turn("x", gone: true, closing: "a"), .goOn)
        XCTAssertEqual(turn("a", gone: false, closing: nil), .none)
        XCTAssertEqual(turn(nil, gone: true, closing: "a"), .none) // a window without an icon
    }

    func testFrozenAppIsNotAskedOnceTheUserHasGoneOn() {
        let u = Unresponsive()
        u.leave([1, 2])
        XCTAssertFalse(u.skips(1)) // answers so far
        u.note(1, failed: true, after: 0.01) // it has quit, say
        XCTAssertFalse(u.skips(1))
        u.note(1, failed: true, after: 1)
        XCTAssertTrue(u.skips(1))
        XCTAssertFalse(u.skips(2))
        u.lift() // the next one has its turn
        XCTAssertFalse(u.skips(1))
        u.leave([1])
        XCTAssertTrue(u.skips(1)) // still silent
        u.note(1, failed: false, after: 0.9) // slow, but it answers
        XCTAssertFalse(u.skips(1))
        u.note(3, failed: true, after: 1)
        XCTAssertFalse(u.skips(3)) // the user is waiting for that one
    }

    func testSecondDoubleClickGoesBack() {
        let screen = CGRect(x: 0, y: 30, width: 1920, height: 1050), group = CGRect(x: 180, y: 190, width: 880, height: 530)
        for side in [ListSide.left, .top] {
            let zoomed = Layout.window(in: screen, side)
            func zoom(_ g: CGRect, _ before: CGRect?, _ now: CGRect, resized: Bool = true, clicked: Bool = true) -> [CGRect?] {
                let z = Layout.zoom(g, before: before, to: now, resized: resized, clicked: clicked, in: screen, side)
                return [z.back, z.before]
            }
            XCTAssertEqual(zoom(group, nil, screen), [nil, group])
            XCTAssertEqual(zoom(group, nil, screen, clicked: false), [nil, group]) // from the menu
            // The app zooms again, or goes back by itself to a size of its own.
            XCTAssertEqual(zoom(zoomed, group, screen), [group, nil])
            XCTAssertEqual(zoom(zoomed, group, CGRect(x: 5, y: 40, width: 700, height: 500)), [group, nil])
            // Another member has restored its window.
            XCTAssertEqual(zoom(zoomed, group, screen, clicked: false), [nil, group])
            // Moved or resized by the user since: nothing to go back to.
            XCTAssertEqual(zoom(zoomed, group, zoomed.offsetBy(dx: 40, dy: 0), resized: false), [nil, nil])
            XCTAssertEqual(zoom(zoomed, group, CGRect(x: 60, y: 40, width: 700, height: 500), clicked: false), [nil, nil])
        }
    }

    func testOnlyWhatAppClanHasHiddenIsItsToShow() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let hidden = HiddenApps(directory: dir)
        try hidden.insert("a", pid: 1)
        XCTAssertTrue(hidden.contains("a", pid: 1))
        XCTAssertFalse(hidden.contains("a", pid: 2)) // started again since, and hidden by the user
        XCTAssertFalse(hidden.contains("b", pid: 1))
        try hidden.remove("a")
        XCTAssertFalse(hidden.contains("a", pid: 1))
    }
}
