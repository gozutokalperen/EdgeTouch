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
}
