//
//  MigratorApp.swift
//  IBM Data Shift
//
//  Created by Simone Martorelli on 14/11/2023.
//  © Copyright IBM Corp. 2023, 2026
//  SPDX-License-Identifier: Apache2.0
//

import AppKit
import SwiftUI
import IOKit.pwr_mgt

@main
struct MigratorApp: App {
    
    // Integrates a traditional AppDelegate to use functionalities not supported by SwiftUI.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    
    // MARK: - State Variables
    
    @State private var currentWindow: NSWindow?
    @State private var presentedResource: ResourceSheet?
    
    // MARK: - Views
    
    // Defines the main content and behavior of the app's window.
    var body: some Scene {
        WindowGroup {
            MainView()
                .background(WindowAccessor(window: self.$currentWindow))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("accessibility.mainWindow.label")
                .sheet(item: $presentedResource) { resource in
                    if let url = resource.url {
                        ResourceView(title: resource.title.localized, resource: url)
                            .frame(width: 700, height: 600)
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .appVisibility) { }
            CommandGroup(replacing: .systemServices) { }
            CommandGroup(replacing: .appTermination) {
                if AppContext.termsConditionsURL != nil {
                    Button("common.app.menu.label.termsandconditon") {
                        self.toggleSheet(.termsAndConditions)
                    }
                }
                if AppContext.privacyPolicyURL != nil {
                    Button("common.app.menu.label.privacypolicy") {
                        self.toggleSheet(.privacyPolicy)
                    }
                }
                if AppContext.thirdPartyNoticesURL != nil {
                    Button("common.app.menu.label.tpnotices") {
                        self.toggleSheet(.thirdPartyNotices)
                    }
                }
                Divider()
                Button(String(format: "common.app.quit.menu.button".localized, Bundle.main.name)) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizabilityContentSize()
    }
    
    private func toggleSheet(_ type: ResourceSheet) {
        guard currentWindow != nil, type.url != nil else { return }
        presentedResource = presentedResource == type ? nil : type
    }
}

enum ResourceSheet: String, Identifiable {
    case termsAndConditions
    case privacyPolicy
    case thirdPartyNotices

    var id: String { rawValue }

    var title: String {
        switch self {
        case .termsAndConditions:
            return "common.app.menu.label.termsandconditon"
        case .privacyPolicy:
            return "common.app.menu.label.privacypolicy"
        case .thirdPartyNotices:
            return "common.app.menu.label.tpnotices"
        }
    }

    var url: URL? {
        switch self {
        case .termsAndConditions:
            return AppContext.termsConditionsURL
        case .privacyPolicy:
            return AppContext.privacyPolicyURL
        case .thirdPartyNotices:
            return AppContext.thirdPartyNoticesURL
        }
    }
}
