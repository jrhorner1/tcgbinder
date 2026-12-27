// Card pictures (from Scryfall or TCGdex), kept in memory once loaded so lists redrawing (a search,
// a reload after an edit) show them at once instead of starting over.

import SwiftUI
import UIKit

/// Loaded pictures, by URL. The system empties it when memory runs short.
private let pictures: NSCache<NSURL, UIImage> = {
  let c = NSCache<NSURL, UIImage>()
  c.countLimit = 600
  return c
}()

struct CardImage: View {
  let url: URL?
  var fit = false
  /// Shown instead when `url` isn't a picture (a card with no back face: the card back).
  var fallback: URL? = nil
  @State private var image: UIImage?

  var body: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
      } else {
        Color.secondary.opacity(0.15)
      }
    }
    .task(id: url) { await load() }
  }

  private func load() async {
    guard let url else { image = nil; return }
    if let cached = pictures.object(forKey: url as NSURL) { image = cached; return }
    image = nil
    if let loaded = await cardPicture(url, fallback: fallback) { image = loaded }
  }
}

/// A card picture, from memory if it's been loaded, else downloaded (and kept). A `url`
/// that isn't a picture (a 404) gives `fallback`'s instead.
func cardPicture(_ url: URL?, fallback: URL? = nil) async -> UIImage? {
  guard let url else { return nil }
  if let cached = pictures.object(forKey: url as NSURL) { return cached }
  for candidate in [url, fallback].compactMap({ $0 }) {
    switch await PictureLoader.shared.load(candidate) {
    case .picture(let loaded):
      pictures.setObject(loaded, forKey: url as NSURL)
      return loaded
    case .notPicture: continue // a 404: try the fallback
    case .failed: return nil
    }
  }
  return nil
}

/// Downloads card pictures politely: a few at a time (a set's grid or carousel would
/// otherwise ask the image server for dozens at once), one download per picture however
/// many screens want it, and waiting when the server says it's busy (429 or 503).
actor PictureLoader {
  static let shared = PictureLoader()

  enum Outcome { case picture(UIImage), notPicture, failed }

  /// The most downloads at once.
  private let limit = 6
  private var running = 0
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private var inFlight: [URL: Task<Outcome, Never>] = [:]

  func load(_ url: URL) async -> Outcome {
    if let task = inFlight[url] { return await task.value }
    let task = Task { await self.download(url) }
    inFlight[url] = task
    let outcome = await task.value
    inFlight[url] = nil
    return outcome
  }

  private func download(_ url: URL) async -> Outcome {
    await acquire()
    defer { release() }
    // A file (a card back built in) or the web; a busy server is tried again after a wait.
    for attempt in 0..<4 {
      guard let (data, response) = try? await URLSession.shared.data(from: url) else {
        try? await Task.sleep(for: .seconds(1))
        continue
      }
      let status = (response as? HTTPURLResponse)?.statusCode ?? 200
      if status == 429 || status == 503 {
        let after = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 0
        try? await Task.sleep(for: .seconds(max(after, Double(2 << attempt))))
        continue
      }
      guard status < 400, let image = UIImage(data: data) else { return .notPicture }
      return .picture(image)
    }
    return .failed
  }

  private func acquire() async {
    if running < limit { running += 1; return }
    await withCheckedContinuation { waiting.append($0) }
  }

  private func release() {
    if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
  }
}
