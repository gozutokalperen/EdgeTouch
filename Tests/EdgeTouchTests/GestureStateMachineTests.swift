import Foundation
import Testing
@testable import EdgeTouch

struct GestureStateMachineTests {
    private let defaultConfig = GestureConfiguration()

    @Test func rightEdgeVerticalSlideAdjustsVolume() {
        let sm = EdgeGestureStateMachine()

        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.40)], configuration: defaultConfig).isEmpty)
        // Within deadzone (< 0.032)
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.415)], configuration: defaultConfig).isEmpty)

        // Past deadzone vertically
        let events = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.46)], configuration: defaultConfig)
        #expect(events.count == 2)
        #expect(events.first == .began(zone: .right))
        if case .changed(let zone, let delta) = events[1] {
            #expect(zone == .right)
            #expect(delta > 0)
        } else {
            Issue.record("Expected .changed event")
        }

        // Lift finger -> ended
        #expect(sm.process(samples: [], configuration: defaultConfig) == [.ended(zone: .right)])
    }

    @Test func allFourEdgesDetectedWithDefaultThickness() {
        let cases: [(EdgeZone, TouchSample, TouchSample)] = [
            (.right, TouchSample(id: 1, x: 0.90, y: 0.50), TouchSample(id: 1, x: 0.90, y: 0.56)),
            (.left, TouchSample(id: 2, x: 0.10, y: 0.50), TouchSample(id: 2, x: 0.10, y: 0.56)),
            (.top, TouchSample(id: 3, x: 0.50, y: 0.90), TouchSample(id: 3, x: 0.56, y: 0.90)),
            (.bottom, TouchSample(id: 4, x: 0.50, y: 0.10), TouchSample(id: 4, x: 0.56, y: 0.10))
        ]

        for (expectedZone, start, move) in cases {
            let sm = EdgeGestureStateMachine()
            #expect(sm.process(samples: [start], configuration: defaultConfig).isEmpty)
            let events = sm.process(samples: [move], configuration: defaultConfig)
            #expect(events.first == .began(zone: expectedZone))
            #expect(sm.activeZone == expectedZone)
        }
    }

    @Test func customEdgeThickness8And18Percent() {
        let narrow = GestureConfiguration(edgeThickness: 0.08)
        let smNarrow = EdgeGestureStateMachine()
        #expect(smNarrow.process(samples: [TouchSample(id: 1, x: 0.90, y: 0.50)], configuration: narrow).isEmpty)
        #expect(smNarrow.process(samples: [TouchSample(id: 1, x: 0.90, y: 0.58)], configuration: narrow).isEmpty)
        #expect(smNarrow.activeZone == nil)

        let wide = GestureConfiguration(edgeThickness: 0.18)
        let smWide = EdgeGestureStateMachine()
        #expect(smWide.process(samples: [TouchSample(id: 1, x: 0.84, y: 0.50)], configuration: wide).isEmpty)
        let events = smWide.process(samples: [TouchSample(id: 1, x: 0.84, y: 0.56)], configuration: wide)
        #expect(events.first == .began(zone: .right))
    }

    @Test func inwardPerpendicularSwipeIgnored() {
        let sm = EdgeGestureStateMachine()
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.95, y: 0.50)], configuration: defaultConfig).isEmpty)
        // Swipe left toward center from right edge -> ignored
        let events = sm.process(samples: [TouchSample(id: 1, x: 0.86, y: 0.50)], configuration: defaultConfig)
        #expect(events.isEmpty)
        #expect(sm.activeZone == nil)
        // Further vertical drag stays ignored until finger lifts
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.86, y: 0.70)], configuration: defaultConfig).isEmpty)
    }

    @Test func zoneRemainsLockedWhenDriftingInward() {
        let sm = EdgeGestureStateMachine()
        _ = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.40)], configuration: defaultConfig)
        let begin = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.46)], configuration: defaultConfig)
        #expect(begin.first == .began(zone: .right))

        // Drift way inward to X=0.50 while still sliding vertically
        let drift = sm.process(samples: [TouchSample(id: 1, x: 0.50, y: 0.52)], configuration: defaultConfig)
        #expect(drift.count == 1)
        if case .changed(let zone, let delta) = drift[0] {
            #expect(zone == .right)
            #expect(delta > 0)
        } else {
            Issue.record("Expected locked .right .changed event")
        }

        #expect(sm.process(samples: [], configuration: defaultConfig) == [.ended(zone: .right)])
    }

    @Test func multiFingerCancelsAndStaysIgnoredUntilLift() {
        let sm = EdgeGestureStateMachine()
        _ = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.40)], configuration: defaultConfig)
        _ = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.48)], configuration: defaultConfig)
        #expect(sm.activeZone == .right)

        // Second finger touches down
        let cancelEvents = sm.process(
            samples: [TouchSample(id: 1, x: 0.94, y: 0.50), TouchSample(id: 2, x: 0.50, y: 0.50)],
            configuration: defaultConfig
        )
        #expect(cancelEvents == [.ended(zone: .right)])
        #expect(sm.activeZone == nil)

        // Even after second finger lifts, first finger stays ignored until all lift
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.60)], configuration: defaultConfig).isEmpty)
        #expect(sm.process(samples: [], configuration: defaultConfig).isEmpty)

        // New single-finger gesture works again
        _ = sm.process(samples: [TouchSample(id: 3, x: 0.94, y: 0.40)], configuration: defaultConfig)
        let restarted = sm.process(samples: [TouchSample(id: 3, x: 0.94, y: 0.48)], configuration: defaultConfig)
        #expect(restarted.first == .began(zone: .right))
    }

    @Test func palmRejection() {
        let sm = EdgeGestureStateMachine()
        #expect(
            sm.process(samples: [TouchSample(id: 1, x: 0.95, y: 0.50, majorAxis: 28.0)], configuration: defaultConfig).isEmpty
        )
        #expect(
            sm.process(samples: [TouchSample(id: 1, x: 0.95, y: 0.65, majorAxis: 28.0)], configuration: defaultConfig).isEmpty
        )
        #expect(sm.activeZone == nil)
    }

    @Test func cornerDisambiguationByAxis() {
        // Top-right corner, vertical drag -> .right
        let smVert = EdgeGestureStateMachine()
        _ = smVert.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.94)], configuration: defaultConfig)
        #expect(
            smVert.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.86)], configuration: defaultConfig).first == .began(zone: .right)
        )

        // Top-right corner, horizontal drag -> .top
        let smHoriz = EdgeGestureStateMachine()
        _ = smHoriz.process(samples: [TouchSample(id: 2, x: 0.94, y: 0.94)], configuration: defaultConfig)
        #expect(
            smHoriz.process(samples: [TouchSample(id: 2, x: 0.86, y: 0.94)], configuration: defaultConfig).first == .began(zone: .top)
        )
    }

    @Test func sensitivityAndInvertDirection() {
        let normal = GestureConfiguration(sensitivity: 1.0, invertDirection: false)
        let invertedFast = GestureConfiguration(sensitivity: 2.0, invertDirection: true)

        let sm1 = EdgeGestureStateMachine()
        _ = sm1.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.50)], configuration: normal)
        let e1 = sm1.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.55)], configuration: normal)

        let sm2 = EdgeGestureStateMachine()
        _ = sm2.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.50)], configuration: invertedFast)
        let e2 = sm2.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.55)], configuration: invertedFast)

        guard case .changed(_, let d1) = e1.last, case .changed(_, let d2) = e2.last else {
            Issue.record("Expected changed events")
            return
        }
        #expect(abs(d2 - (-2.0 * d1)) < 0.0001)
    }

    @Test func disabledZoneIgnored() {
        let config = GestureConfiguration(rightEdgeEnabled: false)
        let sm = EdgeGestureStateMachine()
        _ = sm.process(samples: [TouchSample(id: 1, x: 0.95, y: 0.50)], configuration: config)
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.95, y: 0.60)], configuration: config).isEmpty)
        #expect(sm.activeZone == nil)
    }

    @Test func mediaScrubSpanScalesProportionallyWithDuration() {
        #expect(SystemController.mediaScrubSpanSeconds(forDuration: 0) == 60.0)
        #expect(SystemController.mediaScrubSpanSeconds(forDuration: 45) == 25.0)
        #expect(abs(SystemController.mediaScrubSpanSeconds(forDuration: 200) - 70.0) < 0.001)
        #expect(abs(SystemController.mediaScrubSpanSeconds(forDuration: 600) - 132.0) < 0.001)
        #expect(SystemController.mediaScrubSpanSeconds(forDuration: 7200) == 420.0)
    }

    @Test func automaticSystemLanguageLocalizationAndCompleteness() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let localizationDir = projectRoot.appendingPathComponent("Resources/Localization")
        let bundle = try #require(Bundle(url: localizationDir))

        #expect(L10n.string("edge.right.title", preferredLanguages: ["tr-TR"], bundle: bundle) == "Ses Seviyesi")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["en-US"], bundle: bundle) == "Volume")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["de-DE"], bundle: bundle) == "Lautstärke")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["de-AT"], bundle: bundle) == "Lautstärke")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["es-MX"], bundle: bundle) == "Volumen")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["fr-CA"], bundle: bundle) == "Volume")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["pt-PT"], bundle: bundle) == "Volume")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["ja-JP"], bundle: bundle) == "音量")
        #expect(L10n.string("edge.right.title", preferredLanguages: ["zh-Hans-CN"], bundle: bundle) == "音量")
        #expect(L10n.format("settings.preview.edge_width_format", 12, preferredLanguages: ["tr-TR"], bundle: bundle) == "Kenar Genişliği: %12")
        // Unknown system language falls back cleanly to English.
        #expect(L10n.string("edge.right.title", preferredLanguages: ["zz-ZZ"], bundle: bundle) == "Volume")

        // Verify key completeness across all 12 .lproj bundles.
        let expectedLanguages = ["en", "tr", "de", "fr", "es", "it", "pt-BR", "ru", "ja", "ko", "zh-Hans", "ar"]
        let enPath = localizationDir.appendingPathComponent("en.lproj/Localizable.strings")
        let enDict = try #require(NSDictionary(contentsOf: enPath) as? [String: String])
        #expect(enDict.count >= 50)

        for lang in expectedLanguages {
            let path = localizationDir.appendingPathComponent("\(lang).lproj/Localizable.strings")
            let dict = try #require(NSDictionary(contentsOf: path) as? [String: String], "Missing \(lang)")
            for key in enDict.keys {
                let value = dict[key]
                #expect(value != nil && !(value?.isEmpty ?? true), "Missing key '\(key)' in \(lang)")
            }
        }
    }

    @Test func semanticVersionComparisonAndBuildTieBreaker() {
        #expect(SemanticVersion("1.10.0")! > SemanticVersion("1.2.0")!)
        #expect(SemanticVersion("v1.0.1")! > SemanticVersion("1.0.0")!)
        #expect(SemanticVersion("1.0") == SemanticVersion("1.0.0"))
        #expect(SemanticVersion("bad-version") == nil)

        #expect(SemanticVersion.isNewer(remoteVersion: "1.0.1", remoteBuild: 1, currentVersion: "1.0.0", currentBuild: 5))
        #expect(SemanticVersion.isNewer(remoteVersion: "1.0.0", remoteBuild: 2, currentVersion: "1.0.0", currentBuild: 1))
        #expect(!SemanticVersion.isNewer(remoteVersion: "1.0.0", remoteBuild: 1, currentVersion: "1.0.0", currentBuild: 1))
        #expect(!SemanticVersion.isNewer(remoteVersion: "0.9.9", remoteBuild: 99, currentVersion: "1.0.0", currentBuild: 1))
    }

    @Test func updateManifestValidationAndSHA256() throws {
        let json = """
        {
          "version": "1.2.0",
          "build": 7,
          "pubDate": "2026-12-27T01:00:00Z",
          "minMacOSVersion": "13.0",
          "downloadURL": "https://example.com/EdgeTouch-1.2.0-arm64.zip",
          "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
          "releaseNotes": "Auto-update test"
        }
        """.data(using: .utf8)!

        let manifest = try JSONDecoder().decode(UpdateManifest.self, from: json)
        #expect(manifest.version == "1.2.0")
        #expect(manifest.build == 7)
        #expect(UpdateManifest.isValidSHA256(manifest.sha256))
        #expect(!UpdateManifest.isValidSHA256("not-a-hash"))

        #expect(UpdateManifest.isAllowedFeedOrDownloadURL(URL(string: "https://example.com/appcast.json")!))
        #expect(UpdateManifest.isAllowedFeedOrDownloadURL(URL(string: "http://localhost:8080/appcast.json")!))
        #expect(UpdateManifest.isAllowedFeedOrDownloadURL(URL(string: "http://127.0.0.1:8080/appcast.json")!))
        #expect(!UpdateManifest.isAllowedFeedOrDownloadURL(URL(string: "http://example.com/appcast.json")!))

        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("edgetouch-sha-\(UUID().uuidString).txt")
        try Data("EdgeTouch".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }
        let digest = try UpdateManager.sha256Hex(of: tempFile)
        #expect(digest == "73d36f5f697d5eae5bea991fbc81f89c5eb18ba852e20733fb079b73a1fc1207")
    }

    @Test func deadzoneAndAspectRatioSensitivityCalibration() {
        let sm = EdgeGestureStateMachine()
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.40)], configuration: defaultConfig).isEmpty)
        // 2.0% travel stays below the 2.5% deadzone.
        #expect(sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.42)], configuration: defaultConfig).isEmpty)
        #expect(sm.activeZone == nil)
        // 3.5% travel locks cleanly into .right.
        let engaged = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.435)], configuration: defaultConfig)
        #expect(engaged.first == .began(zone: .right))

        // 75% vertical sweep at 1.0x should cover ~100% range (0.75 * 1.35 = 1.0125).
        let smVert = EdgeGestureStateMachine()
        _ = smVert.process(samples: [TouchSample(id: 10, x: 0.94, y: 0.12)], configuration: defaultConfig)
        let eVert = smVert.process(samples: [TouchSample(id: 10, x: 0.94, y: 0.87)], configuration: defaultConfig)
        if case .changed(_, let delta) = eVert.last {
            #expect(delta >= 0.95 && delta <= 1.15)
        } else {
            Issue.record("Expected calibrated vertical delta")
        }

        // Aspect-ratio normalization: horizontal gain is higher than vertical gain.
        let smHoriz = EdgeGestureStateMachine()
        _ = smHoriz.process(samples: [TouchSample(id: 11, x: 0.20, y: 0.94)], configuration: defaultConfig)
        let eHoriz = smHoriz.process(samples: [TouchSample(id: 11, x: 0.78, y: 0.94)], configuration: defaultConfig)
        if case .changed(_, let delta) = eHoriz.last {
            #expect(delta >= 0.95 && delta <= 1.10)
        } else {
            Issue.record("Expected calibrated horizontal delta")
        }
    }

    @Test func endedCancelledStatesAndRapidEdgeSwitchNeverStuck() {
        // Explicit breakTouch (5), outOfRange (7), notTracking (0) immediately end active gesture.
        for endState: Int32 in [5, 7, 0] {
            let sm = EdgeGestureStateMachine()
            _ = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.40, state: 4)], configuration: defaultConfig)
            let began = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.48, state: 4)], configuration: defaultConfig)
            #expect(began.first == .began(zone: .right))
            #expect(sm.activeZone == .right)

            let ended = sm.process(samples: [TouchSample(id: 1, x: 0.94, y: 0.48, state: endState)], configuration: defaultConfig)
            #expect(ended == [.ended(zone: .right)])
            #expect(sm.activeZone == nil)
        }

        // Rapid switch from an ignored center touch to a new edge touch ID without a 0-finger gap.
        let sm = EdgeGestureStateMachine()
        _ = sm.process(samples: [TouchSample(id: 10, x: 0.50, y: 0.50, state: 4)], configuration: defaultConfig)
        #expect(sm.activeZone == nil)
        _ = sm.process(samples: [TouchSample(id: 11, x: 0.06, y: 0.30, state: 4)], configuration: defaultConfig)
        let switched = sm.process(samples: [TouchSample(id: 11, x: 0.06, y: 0.38, state: 4)], configuration: defaultConfig)
        #expect(switched.first == .began(zone: .left))
        #expect(sm.activeZone == .left)
    }

    @Test func keyboardBacklightFilterEMAAndThrottleGating() {
        var filter = KeyboardBacklightFilter(initialValue: 0.50, alpha: 0.35, minWriteInterval: 0.036, minStepDelta: 0.015)
        filter.reset(to: 0.50, now: 1.000)

        // Small jitter (< 0.015 delta) never triggers a hardware write even after the throttle window.
        let jitter = filter.update(rawTarget: 0.508)
        #expect(jitter > 0.50 && jitter < 0.508)
        #expect(filter.consumeWriteIfNeeded(now: 1.050) == nil)

        // Larger move within 36ms window is held back (prevents rapid LED flicker).
        _ = filter.update(rawTarget: 0.80)
        #expect(filter.consumeWriteIfNeeded(now: 1.010) == nil)

        // Once 36ms elapses and delta >= 0.015, smoothed value is written.
        let firstWrite = filter.consumeWriteIfNeeded(now: 1.040)
        #expect(firstWrite != nil)
        #expect(firstWrite! > 0.55 && firstWrite! < 0.80)

        // Endpoint snap guarantees exact 0.0 and 1.0 on final flush.
        let zeroSnap = filter.update(rawTarget: 0.004)
        #expect(zeroSnap == 0.0)
        #expect(filter.consumeWriteIfNeeded(now: 1.045, force: true) == 0.0)

        let fullSnap = filter.update(rawTarget: 0.996)
        #expect(fullSnap == 1.0)
        #expect(filter.consumeWriteIfNeeded(now: 1.046, force: true) == 1.0)
    }

    @MainActor
    @Test func builtInFeedURLAndAppcastXMLParsing() throws {
        #expect(AppSettings.builtInUpdateFeedURL == "https://raw.githubusercontent.com/gozutokalperen/EdgeTouch/main/appcast.xml")

        // Verify legacy appcast.json URL migrates to built-in appcast.xml automatically.
        let suiteName = "EdgeTouchFeedTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("https://github.com/gozutokalperen/EdgeTouch/releases/latest/download/appcast.json", forKey: "EdgeTouch.updateFeedURL")
        let settings = AppSettings(defaults: defaults)
        #expect(settings.updateFeedURL == AppSettings.builtInUpdateFeedURL)

        // Verify repo-root appcast.xml parses cleanly for v1.0.2 (build 3).
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let xmlData = try Data(contentsOf: projectRoot.appendingPathComponent("appcast.xml"))
        let manifest = try #require(UpdateManifest.parseAppcastXML(xmlData))
        #expect(manifest.version == "1.0.2")
        #expect(manifest.build == 3)
        #expect(manifest.minMacOSVersion == "13.0")
        #expect(manifest.downloadURL == "https://github.com/gozutokalperen/EdgeTouch/releases/download/v1.0.2/EdgeTouch-1.0.2-universal.zip")
        #expect(manifest.releaseNotes?.contains("Sleep Mode") == true)
    }

    @Test func tripleTapDetectorAndSleepModeSuspension() {
        var detector = TripleTapDetector()

        // Valid 3 rapid single-finger taps within 0.45s and <15pt movement.
        let t1 = detector.process(samples: [TouchSample(id: 1, x: 0.50, y: 0.50, state: 4)], timestamp: 1.00)
        let t2 = detector.process(samples: [], timestamp: 1.05)
        let t3 = detector.process(samples: [TouchSample(id: 2, x: 0.51, y: 0.50, state: 4)], timestamp: 1.15)
        let t4 = detector.process(samples: [], timestamp: 1.20)
        let t5 = detector.process(samples: [TouchSample(id: 3, x: 0.50, y: 0.51, state: 4)], timestamp: 1.30)
        let t6 = detector.process(samples: [], timestamp: 1.35)
        #expect(!t1 && !t2 && !t3 && !t4 && !t5)
        #expect(t6)

        // Cooldown suppresses immediate re-trigger within 0.45s.
        let c1 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 1.40)
        let c2 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 1.50)
        let c3 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 1.60)
        #expect(!c1 && !c2 && !c3)

        // Large movement (>=15pt) resets click sequence and does not trigger.
        detector.reset()
        let m1 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 3.00)
        let m2 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 3.12)
        let m3 = detector.recordClick(location: CGPoint(x: 130, y: 100), timestamp: 3.24)
        #expect(!m1 && !m2 && !m3)

        // Slow spacing (>0.45s) does not trigger.
        detector.reset()
        let s1 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 5.00)
        let s2 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 5.30)
        let s3 = detector.recordClick(location: CGPoint(x: 100, y: 100), timestamp: 5.60)
        #expect(!s1 && !s2 && !s3)

        // 2-finger tap and palm touches never trigger.
        detector.reset()
        let p1 = detector.process(samples: [
            TouchSample(id: 1, x: 0.5, y: 0.5, state: 4),
            TouchSample(id: 2, x: 0.55, y: 0.5, state: 4)
        ], timestamp: 7.00)
        let p2 = detector.process(samples: [], timestamp: 7.05)
        let p3 = detector.process(samples: [TouchSample(id: 3, x: 0.5, y: 0.5, state: 4, majorAxis: 30.0)], timestamp: 7.15)
        let p4 = detector.process(samples: [], timestamp: 7.20)
        #expect(!p1 && !p2 && !p3 && !p4)

        // EdgeGestureStateMachine freezes all edges in Sleep Mode and resumes immediately after.
        let sm = EdgeGestureStateMachine()
        let sleepingConfig = GestureConfiguration(isSleepMode: true)
        #expect(sm.process(samples: [TouchSample(id: 10, x: 0.94, y: 0.40)], configuration: sleepingConfig).isEmpty)
        #expect(sm.process(samples: [TouchSample(id: 10, x: 0.94, y: 0.55)], configuration: sleepingConfig).isEmpty)
        #expect(sm.activeZone == nil)

        let awakeConfig = GestureConfiguration(isSleepMode: false)
        _ = sm.process(samples: [TouchSample(id: 11, x: 0.94, y: 0.40)], configuration: awakeConfig)
        let resumed = sm.process(samples: [TouchSample(id: 11, x: 0.94, y: 0.50)], configuration: awakeConfig)
        #expect(resumed.first == .began(zone: .right))
        #expect(sm.activeZone == .right)
    }

    @Test func launchAtLoginDefaultOnFirstLaunchOnly() throws {
        let suiteName = "EdgeTouchLoginTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var registerCount = 0
        let first = LaunchAtLoginManager.initializeDefaultIfNeeded(defaults: defaults) {
            registerCount += 1
        }
        #expect(first)
        #expect(registerCount == 1)
        #expect(defaults.bool(forKey: LaunchAtLoginManager.initializedDefaultsKey))

        // Subsequent launches must respect user choice and NOT re-register.
        let second = LaunchAtLoginManager.initializeDefaultIfNeeded(defaults: defaults) {
            registerCount += 1
        }
        #expect(!second)
        #expect(registerCount == 1)
    }
}
