// The data folder chosen with the Files app's folder picker. An app may open a folder
// outside its own only while it holds access to it, and keeps that access between
// launches as a bookmark (stored here in UserDefaults). Files iCloud Drive has offloaded
// to save space are downloaded before the core reads them.

import Foundation

enum FolderAccess {
  private static let key = "dataFolderBookmark"

  /// Starts access to a folder the picker returned, and returns its bookmark.
  static func begin(_ url: URL) throws -> Data {
    _ = url.startAccessingSecurityScopedResource() // kept while the app runs
    return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  /// Remembers the folder now in use (nil: the folder on this device).
  static func remember(_ bookmark: Data?) {
    UserDefaults.standard.set(bookmark, forKey: key)
  }

  /// At launch: regains access to the chosen folder and downloads its offloaded files,
  /// before the core opens it. Never on the main thread.
  static func restore() {
    guard let data = UserDefaults.standard.data(forKey: key) else { return }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
      NSLog("tcgbinder: the chosen data folder can't be found")
      return
    }
    _ = url.startAccessingSecurityScopedResource()
    if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
      remember(fresh)
    }
    download(url, timeout: 10)
  }

  /// Downloads the files under `dir` that are in iCloud but not on this device, waiting
  /// up to `timeout` seconds. Returns how many are still missing.
  @discardableResult
  static func download(_ dir: URL, timeout: TimeInterval) -> Int {
    var wanted = offloaded(dir)
    for u in wanted { try? FileManager.default.startDownloadingUbiquitousItem(at: u) }
    let until = Date().addingTimeInterval(timeout)
    while !wanted.isEmpty && Date() < until {
      Thread.sleep(forTimeInterval: 0.25)
      wanted = offloaded(dir)
    }
    if !wanted.isEmpty { NSLog("tcgbinder: %d files in the data folder aren't downloaded yet", wanted.count) }
    return wanted.count
  }

  /// Offloaded files under `dir`. They may also show as ".name.icloud" placeholders,
  /// which stand for the file of that name.
  private static func offloaded(_ dir: URL) -> [URL] {
    let keys: [URLResourceKey] = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .isDirectoryKey]
    guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) else { return [] }
    var out: [URL] = []
    for case let u as URL in e {
      let name = u.lastPathComponent
      if name.hasPrefix("."), name.hasSuffix(".icloud") {
        out.append(u.deletingLastPathComponent().appendingPathComponent(String(name.dropFirst().dropLast(7))))
        continue
      }
      guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isDirectory != true, v.isUbiquitousItem == true else { continue }
      if v.ubiquitousItemDownloadingStatus != .current { out.append(u) }
    }
    return out
  }
}
