import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Register plugins in the headless engine that runs the background task
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // Must match BackgroundScheduler's unique name and Info.plist's
    // BGTaskSchedulerPermittedIdentifiers. After each run iOS reschedules the
    // task with this fixed delay (daily, the shortest CheckFrequency).
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "backgroundTask",
      earliestBeginInSeconds: NSNumber(value: 24 * 60 * 60)
    )
    // The periodic task above only checks for updates; it schedules this
    // processing task to download them, as that takes longer than the ~30
    // seconds a refresh task gets. Must match backgroundDownloadTask in
    // background_task.dart and Info.plist's BGTaskSchedulerPermittedIdentifiers.
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "backgroundDownload")
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
