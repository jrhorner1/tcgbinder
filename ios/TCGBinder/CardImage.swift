// Card pictures from Scryfall, kept in memory once loaded so lists redrawing (a search,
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
    // Twice: a list scrolling past can cancel the first try.
    for _ in 0..<2 {
      guard let (data, _) = try? await URLSession.shared.data(from: candidate) else {
        if Task.isCancelled { return nil }
        continue
      }
      // An answer that isn't a picture (a 404): try the fallback.
      guard let loaded = UIImage(data: data) else { break }
      pictures.setObject(loaded, forKey: url as NSURL)
      return loaded
    }
  }
  return nil
}
