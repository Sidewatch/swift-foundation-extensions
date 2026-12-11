//
//  SystemSummary.swift
//  FoundationExtensions
//
//  Which build of an app, on which macOS, on which Mac: what whoever supports it asks first.
//
//  Created by David Sherlock on 12/11/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation

/// Which build of an app, on which macOS, on which Mac: what whoever supports it asks first, as a few lines
/// to paste into a message.
///
/// Technical facts only. Nothing here says who the person is or what they work on: no user name, no
/// computer name, no path. Always in English, because it is read by the person supporting the app.
public struct SystemSummary: Sendable, Equatable {
    /// The app's name.
    public let appName: String
    /// Its version as people see it (`CFBundleShortVersionString`); empty when the bundle names none.
    public let appVersion: String
    /// Its build number (`CFBundleVersion`); empty when the bundle names none.
    public let appBuild: String
    /// macOS's version, such as "27.2".
    public let systemVersion: String
    /// macOS's build; empty when it cannot be read.
    public let systemBuild: String
    /// The Mac's model identifier, such as "Mac16,5"; empty when it cannot be read.
    public let model: String
    /// Its processor, such as "Apple M4 Max"; empty when it cannot be read.
    public let chip: String
    /// How many processor cores it has; 0 when unknown.
    public let cores: Int
    /// Its memory in bytes; 0 when unknown.
    public let memoryBytes: UInt64
    /// The language the app runs in, such as "en"; empty when unknown.
    public let language: String

    public init(
        appName: String, appVersion: String, appBuild: String, systemVersion: String, systemBuild: String, model: String, chip: String,
        cores: Int, memoryBytes: UInt64, language: String
    ) {
        self.appName = appName
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.systemVersion = systemVersion
        self.systemBuild = systemBuild
        self.model = model
        self.chip = chip
        self.cores = cores
        self.memoryBytes = memoryBytes
        self.language = language
    }

    /// The facts of `bundle`'s app, this macOS and this Mac, read now.
    public static func current(bundle: Bundle = .main) -> SystemSummary {
        let process = ProcessInfo.processInfo
        let system = process.operatingSystemVersion
        func info(_ key: String) -> String { bundle.object(forInfoDictionaryKey: key) as? String ?? "" }
        let name = info("CFBundleName")
        return SystemSummary(
            appName: name.isEmpty ? process.processName : name, appVersion: info("CFBundleShortVersionString"),
            appBuild: info("CFBundleVersion"),
            systemVersion: versionText(system),
            systemBuild: kernelText("kern.osversion"), model: kernelText("hw.model"), chip: kernelText("machdep.cpu.brand_string"),
            cores: process.processorCount, memoryBytes: process.physicalMemory, language: bundle.preferredLocalizations.first ?? "")
    }

    /// The summary as lines to paste, a fact that is unknown left out and never written blank:
    ///
    ///     Sidewatch 0.1.0 (12)
    ///     macOS 27.2 (26C5081f)
    ///     Mac16,5, Apple M4 Max, 16 cores, 128 GB
    ///     Language: en
    public var text: String {
        let app = [appName, appVersion].filter { !$0.isEmpty }.joined(separator: " ") + (appBuild.isEmpty ? "" : " (\(appBuild))")
        let system = "macOS " + systemVersion + (systemBuild.isEmpty ? "" : " (\(systemBuild))")
        let gigabytes = Int((Double(memoryBytes) / 1_073_741_824).rounded())
        let machine = [
            model, chip, cores > 0 ? "\(cores) \(cores == 1 ? "core" : "cores")" : "", gigabytes > 0 ? "\(gigabytes) GB" : "",
        ].filter { !$0.isEmpty }.joined(separator: ", ")
        return [app, system, machine, language.isEmpty ? "" : "Language: \(language)"].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// A version as macOS words its own: "27.2", and "27.2.1" only when there is a patch.
    static func versionText(_ version: OperatingSystemVersion) -> String {
        "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }

    /// A text the kernel keeps under `name`; empty when it keeps none.
    private static func kernelText(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
