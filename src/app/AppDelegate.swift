//
// AppDelegate.swift
// Native macOS Battery Menu Bar Companion App
//

import AppKit
import Security
import SwiftUI

@main
struct ByperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let host = ByperHostController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        host.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        host.handleTerminationCleanup()
    }

    // AuthorizationExecuteWithPrivileges is deprecated-out of the Swift overlay but the
    // C symbol is still present; bridge it directly so the admin dialog is attributed to
    // byper (with Touch ID) instead of "a script started by bash" (the osascript route).
    @_silgen_name("AuthorizationExecuteWithPrivileges")
    private static func authExecuteWithPrivileges(
        _ authorization: AuthorizationRef,
        _ pathToTool: UnsafePointer<CChar>,
        _ options: UInt32,
        _ arguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
        _ communicationsPipe: OpaquePointer?
    ) -> OSStatus

    private func runPrivilegedInstall() {
        // Privileged install via our own helper binary (Resources/byper-installer),
        // executed with AuthorizationExecuteWithPrivileges: the admin dialog is
        // attributed to byper and SecurityAgent can offer Touch ID. `do shell script
        // ... with administrator privileges` routes the request through /bin/sh and
        // shows up as "a script started by bash" instead.
        // Both paths come from the running bundle, so a source install under any
        // account works: the app is the bundle we run from and the CLI is the
        // copy the Makefile stages in Contents/Resources.
        let projectApp = Bundle.main.bundlePath
        let projectCli = Bundle.main.resourceURL?.appendingPathComponent("byper").path
            ?? projectApp + "/Contents/Resources/byper"
        guard FileManager.default.fileExists(atPath: projectApp) else {
            NSLog("byper: install aborted, app bundle not found at %@", projectApp)
            return
        }
        guard FileManager.default.isExecutableFile(atPath: projectCli) else {
            NSLog("byper: install aborted, CLI not found at %@", projectCli)
            return
        }
        guard let helper = Bundle.main.path(forResource: "byper-installer", ofType: nil),
              FileManager.default.isExecutableFile(atPath: helper) else { return }

        var authRef: AuthorizationRef?
        let authFlags: AuthorizationFlags = [.interactionAllowed, .extendRights, .preAuthorize]
        let authStatus: OSStatus = kAuthorizationRightExecute.withCString { namePtr in
            var rightItem = AuthorizationItem(name: namePtr, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &rightItem) { itemsPtr in
                var rights = AuthorizationRights(count: 1, items: itemsPtr)
                return AuthorizationCreate(&rights, nil, authFlags, &authRef)
            }
        }
        guard authStatus == errAuthorizationSuccess, let auth = authRef else { return }
        defer { AuthorizationFree(auth, []) }

        let appArg = strdup(projectApp)
        let cliArg = strdup(projectCli)
        defer { free(appArg); free(cliArg) }
        var argv: [UnsafeMutablePointer<CChar>?] = [appArg, cliArg, nil]
        _ = Self.authExecuteWithPrivileges(auth, helper, 0, &argv, nil)
    }
}
