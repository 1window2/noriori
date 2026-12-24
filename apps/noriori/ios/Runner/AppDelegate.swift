import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var backupFolder: BackupFolderChannel?
  private var filePick: FilePickChannel?
  private var storage: StorageChannel?
  private var mapLabels: MapLabelsChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    backupFolder = BackupFolderChannel(messenger: engineBridge.applicationRegistrar.messenger())
    filePick = FilePickChannel(messenger: engineBridge.applicationRegistrar.messenger())
    storage = StorageChannel(messenger: engineBridge.applicationRegistrar.messenger())
    mapLabels = MapLabelsChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// 지도 엔진이 다는 화면 읽기 이름(지도·나침반·출처)을 앱 언어로 바꾼다. 엔진은 기기 언어로만 단다.
/// 지도 플러그인이 뷰를 내주지 않아 창에서 찾는다. 못 찾으면 엔진의 이름이 그대로 남는다
final class MapLabelsChannel: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.noriori/map_labels", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      guard call.method == "set" else { return result(FlutterMethodNotImplemented) }
      let labels = call.arguments as? [String: String] ?? [:]
      let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
      for map in windows.flatMap({ Self.maps(in: $0) }) {
        map.accessibilityLabel = labels["map"]
        for (part, label) in [("compassView", labels["compass"]), ("attributionButton", labels["about"])]
        where map.responds(to: NSSelectorFromString(part)) {
          (map.value(forKey: part) as? UIView)?.accessibilityLabel = label
        }
      }
      result(nil)
    }
  }

  private static func maps(in view: UIView) -> [UIView] {
    if let type = NSClassFromString("MLNMapView"), view.isKind(of: type) { return [view] }
    return view.subviews.flatMap { maps(in: $0) }
  }
}

/// 가져올 파일 하나를 고른다. 사본을 받아 읽으므로 권한을 남기지 않는다.
/// 데이터 팩을 받기 전에 남은 공간을 본다 (ARCHITECTURE §4.5). 「중요한 용도」 공간은 OS가 비울 수 있는 캐시까지 센다.
final class StorageChannel: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.noriori/storage", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      guard call.method == "freeBytes" else { return result(FlutterMethodNotImplemented) }
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
        return result(FlutterError(code: "storage", message: "path 없음", details: nil))
      }
      do {
        let values = try URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values.volumeAvailableCapacityForImportantUsage {
          result(NSNumber(value: free))
        } else {
          result(nil)
        }
      } catch {
        result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
      }
    }
  }
}

final class FilePickChannel: NSObject, UIDocumentPickerDelegate {
  private var pending: FlutterResult?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "app.noriori/file_pick", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "pick" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self else { return }
      // 선택 창이 이미 떠 있으면 앞 요청을 잃지 않게 새 요청을 취소로 답한다
      guard self.pending == nil else { return result(nil) }
      self.pending = result
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      picker.delegate = self
      var top = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
      while let next = top?.presentedViewController { top = next }
      top?.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    guard let url = urls.first else { return result(nil) }
    // 큰 파일도 화면을 멈추지 않게 읽기는 뒤에서 한다 (Android와 같음)
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let data = try readLimited(url)
        DispatchQueue.main.async {
          result(["name": url.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: data)])
        }
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "file_pick", message: "\(error)", details: nil)) }
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }
}

/// 사용자가 고른 백업 폴더 (ARCHITECTURE §3.7). 책갈피로 다시 연다.
/// 앱 컨테이너 밖이라 앱을 지워도 남는다. 재설치하면 책갈피가 사라져 폴더를 다시 고른다.
final class BackupFolderChannel: NSObject, UIDocumentPickerDelegate {
  private let bookmarkKey = "backup.bookmark"
  private let queue = DispatchQueue(label: "app.noriori.backup")
  private var pending: FlutterResult?
  private var task = UIBackgroundTaskIdentifier.invalid

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "app.noriori/backup_folder", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "status":
      guard let url = try? resolve() else {
        result(UserDefaults.standard.data(forKey: bookmarkKey) == nil
          ? nil : ["name": "", "granted": false])
        return
      }
      // 책갈피가 풀려도 접근이 막히면 다시 골라야 한다 (Android의 유지된 권한 확인과 같음)
      let granted = url.startAccessingSecurityScopedResource()
      if granted { url.stopAccessingSecurityScopedResource() }
      result(["name": url.lastPathComponent, "granted": granted])
    case "pick":
      guard pending == nil else { return result(nil) }
      pending = result
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
      picker.delegate = self
      var top = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
      while let next = top?.presentedViewController { top = next }
      top?.present(picker, animated: true)
    case "names":
      background(result) {
        try self.withFolder { folder in
          try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .map(\.lastPathComponent)
            .filter { $0.hasSuffix(".json") }
        }
      }
    case "read":
      let name = args?["name"] as? String ?? ""
      background(result) {
        // 내려받지 않은 구름 파일은 읽기가 실패한다. 읽지 못한 파일로 다룬다
        let data = try? self.withFolder { try readLimited($0.appendingPathComponent(name)) }
        return data.map { FlutterStandardTypedData(bytes: $0) } as Any
      }
    case "write":
      let name = args?["name"] as? String ?? ""
      let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
      background(result) {
        try self.withFolder { try bytes.write(to: $0.appendingPathComponent(name), options: .atomic) }
        return nil
      }
    case "delete":
      let name = args?["name"] as? String ?? ""
      background(result) {
        try self.withFolder { try FileManager.default.removeItem(at: $0.appendingPathComponent(name)) }
        return nil
      }
    case "beginTask":
      guard task == .invalid else { return result(nil) }
      task = UIApplication.shared.beginBackgroundTask(withName: "backup") { [weak self] in
        self?.endTask()
      }
      result(nil)
    case "endTask":
      endTask()
      result(nil)
    case "excludeFromBackup":
      for path in args?["paths"] as? [String] ?? [] {
        var url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func endTask() {
    guard task != .invalid else { return }
    UIApplication.shared.endBackgroundTask(task)
    task = .invalid
  }

  private func resolve() throws -> URL {
    guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else {
      throw NSError(domain: "backup", code: 1)
    }
    var stale = false
    let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    if stale, url.startAccessingSecurityScopedResource() {
      defer { url.stopAccessingSecurityScopedResource() }
      if let fresh = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
        UserDefaults.standard.set(fresh, forKey: bookmarkKey)
      }
    }
    return url
  }

  private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
    let url = try resolve()
    guard url.startAccessingSecurityScopedResource() else {
      throw NSError(domain: "backup", code: 2)
    }
    defer { url.stopAccessingSecurityScopedResource() }
    return try body(url)
  }

  private func background(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
    queue.async {
      do {
        let value = try work()
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "backup_folder", message: "\(error)", details: nil))
        }
      }
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { pending = nil }
    guard let url = urls.first else {
      pending?(nil)
      return
    }
    // 앱 컨테이너 안은 앱을 지우면 함께 사라진다
    let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    let insideApp = url.resolvingSymlinksInPath().path.hasPrefix(home)
    if insideApp {
      pending?(["name": url.lastPathComponent, "insideApp": true])
      return
    }
    do {
      guard url.startAccessingSecurityScopedResource() else {
        throw NSError(domain: "backup", code: 2)
      }
      defer { url.stopAccessingSecurityScopedResource() }
      let data = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
      UserDefaults.standard.set(data, forKey: bookmarkKey)
      pending?(["name": url.lastPathComponent, "insideApp": false])
    } catch {
      pending?(FlutterError(code: "backup_folder", message: "\(error)", details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }
}

/// 밖에서 온 파일 하나를 읽는 한도. 기록 백업·CSV는 이보다 훨씬 작다 (Android와 같음)
private let maxOutsideFileBytes = 64 * 1024 * 1024

/// 한도를 넘는 파일은 읽지 않는다
private func readLimited(_ url: URL) throws -> Data {
  if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxOutsideFileBytes {
    throw CocoaError(.fileReadTooLarge)
  }
  return try Data(contentsOf: url)
}
