//
//  SystemSummaryTests.swift
//  FoundationExtensionsTests
//
//  The few lines that say which build runs on which macOS and Mac.
//
//  Created by David Sherlock on 12/11/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import XCTest

@testable import FoundationExtensions

final class SystemSummaryTests: XCTestCase {
    private func summary(
        version: String = "0.1.0", build: String = "12", systemBuild: String = "26C5081f", model: String = "Mac16,5",
        chip: String = "Apple M4 Max",
        cores: Int = 16, memory: UInt64 = 137_438_953_472, language: String = "en"
    ) -> SystemSummary {
        SystemSummary(
            appName: "Example", appVersion: version, appBuild: build, systemVersion: "27.2", systemBuild: systemBuild, model: model,
            chip: chip,
            cores: cores, memoryBytes: memory, language: language)
    }

    func testTheLinesToPaste() {
        XCTAssertEqual(
            summary().text, "Example 0.1.0 (12)\nmacOS 27.2 (26C5081f)\nMac16,5, Apple M4 Max, 16 cores, 128 GB\nLanguage: en")
    }

    /// A fact that is unknown is left out: no empty brackets, no dangling comma, no blank line.
    func testAnUnknownFactIsLeftOut() {
        XCTAssertEqual(summary(version: "", build: "").text.components(separatedBy: "\n")[0], "Example")
        XCTAssertEqual(summary(build: "").text.components(separatedBy: "\n")[0], "Example 0.1.0")
        XCTAssertEqual(summary(systemBuild: "").text.components(separatedBy: "\n")[1], "macOS 27.2")
        XCTAssertEqual(summary(model: "", cores: 0).text.components(separatedBy: "\n")[2], "Apple M4 Max, 128 GB")
        XCTAssertEqual(summary(chip: "", memory: 0).text.components(separatedBy: "\n")[2], "Mac16,5, 16 cores")
        XCTAssertEqual(
            summary(model: "", chip: "", cores: 0, memory: 0, language: "").text, "Example 0.1.0 (12)\nmacOS 27.2 (26C5081f)",
            "no line for a Mac nothing is known of, none for an unknown language")
    }

    func testOneCoreIsNotPluralAndMemoryIsRoundedToGigabytes() {
        XCTAssertEqual(
            summary(cores: 1, memory: 8_589_934_592).text.components(separatedBy: "\n")[2], "Mac16,5, Apple M4 Max, 1 core, 8 GB")
        XCTAssertEqual(summary(memory: 17_000_000_000).text.components(separatedBy: "\n")[2], "Mac16,5, Apple M4 Max, 16 cores, 16 GB")
    }

    func testAVersionIsWordedAsMacOSWordsItsOwn() {
        XCTAssertEqual(SystemSummary.versionText(OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)), "27.2")
        XCTAssertEqual(SystemSummary.versionText(OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)), "27.2.1")
        XCTAssertEqual(SystemSummary.versionText(OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)), "28.0")
    }

    /// Read on the Mac running the tests: every fact a Mac has is there, and the text names none of its people.
    func testTheCurrentSummaryReadsThisMac() {
        let now = SystemSummary.current()
        let system = ProcessInfo.processInfo.operatingSystemVersion
        XCTAssertFalse(now.appName.isEmpty)
        XCTAssertTrue(now.systemVersion.hasPrefix("\(system.majorVersion).\(system.minorVersion)"))
        XCTAssertEqual(
            ProcessInfo.processInfo.operatingSystemVersionString, "Version \(now.systemVersion) (Build \(now.systemBuild))",
            "the version and the build as macOS itself words them")
        XCTAssertTrue(now.model.contains(","), "a model identifier, such as Mac16,5: \(now.model)")
        XCTAssertFalse(now.chip.isEmpty)
        XCTAssertFalse(now.chip.contains(","), "a processor's name, not a model identifier: \(now.chip)")
        XCTAssertGreaterThan(now.cores, 0)
        XCTAssertGreaterThan(now.memoryBytes, 0)
        XCTAssertEqual(now.cores, ProcessInfo.processInfo.processorCount)
        XCTAssertEqual(now.memoryBytes, ProcessInfo.processInfo.physicalMemory)
        XCTAssertFalse(now.text.contains(NSUserName()), "no user name")
        XCTAssertFalse(now.text.contains(NSHomeDirectory()), "no path")
        XCTAssertFalse(now.text.contains(ProcessInfo.processInfo.hostName), "no computer name")
    }
}
