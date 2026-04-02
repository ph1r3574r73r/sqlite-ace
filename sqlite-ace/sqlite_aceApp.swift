//
//  sqlite_aceApp.swift
//  sqlite-ace
//

import AppKit
import CoreServices
import SwiftUI

/// Applies the real Dock icon. SwiftUI often shows the generic grid until `NSApp.applicationIconImage` is set.
final class SQLiteAceAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        applyDockIcon()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyDockIcon()
        DispatchQueue.main.async { [weak self] in
            self?.applyDockIcon()
        }
    }

    private func applyDockIcon() {
        let bundle = Bundle.main

        if let path = bundle.path(forResource: "AppIcon", ofType: "icns") {
            if let img = NSImage(contentsOfFile: path) {
                img.isTemplate = false
                NSApp.applicationIconImage = img
            } else if let ref = NSImage(byReferencingFile: path) {
                ref.isTemplate = false
                NSApp.applicationIconImage = ref
            }
            registerWithLaunchServices()
            return
        }

        if let brand = NSImage(named: "BrandLogo") {
            brand.isTemplate = false
            NSApp.applicationIconImage = brand
            registerWithLaunchServices()
            return
        }

        let fallback = NSWorkspace.shared.icon(forFile: bundle.bundlePath)
        fallback.isTemplate = false
        NSApp.applicationIconImage = fallback
        registerWithLaunchServices()
    }

    private func registerWithLaunchServices() {
        LSRegisterURL(URL(fileURLWithPath: Bundle.main.bundlePath) as CFURL, true)
    }
}

@main
struct sqlite_aceApp: App {
    @NSApplicationDelegateAdaptor(SQLiteAceAppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
