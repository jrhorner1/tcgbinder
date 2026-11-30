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
    // Twice: a list scrolling past can cancel the first try.
    for _ in 0..<2 {
      guard let (data, _) = try? await URLSession.shared.data(from: url), let loaded = UIImage(data: data) else {
        if Task.isCancelled { return }
        continue
      }
      pictures.setObject(loaded, forKey: url as NSURL)
      image = loaded
      return
    }
  }
}
