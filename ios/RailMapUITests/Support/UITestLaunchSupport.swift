import RailPresentation
import XCTest
import UIKit

/// UI cases describe the scenario; this is the only place that launches it.
@MainActor
enum UITestLaunchSupport {
    /// Catalyst has no device orientation. Sending this command to its
    /// XCTest daemon aborts the runner before the app can launch.
    static func orientDevice(_ orientation: UIDeviceOrientation) {
        #if !targetEnvironment(macCatalyst)
        XCUIDevice.shared.orientation = orientation
        #endif
    }

    static func launch(_ app: XCUIApplication, storage: UITestLaunchConfiguration.Storage = .isolated) {
        var config = app.uiTestLaunch.preparedForLaunch(storage: storage)
        // The region preference is shared across isolated databases. A seeded
        // scenario must not inherit another case's filter (e.g. Taiwan).
        if storage == .isolated, !app.launchArguments.contains("-region-scope"),
           config[.statsRegion] == nil, config[.statsArea] == nil,
           config[.sample] != nil || config[.storeBase64] != nil {
            config[.statsRegion] = "all"
        }
        app.uiTestLaunch = config
        app.launch()
    }
}

extension XCUIApplication {
    var uiTestLaunch: UITestLaunchConfiguration {
        get { UITestLaunchConfiguration(environment: launchEnvironment) }
        set { launchEnvironment = newValue.environment }
    }
}
