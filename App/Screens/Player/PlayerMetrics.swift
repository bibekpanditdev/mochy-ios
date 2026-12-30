import CoreGraphics

/// Where things sit on the mini player, the full player and its pages. Values: docs/UI_SPEC.md, sections 3–5.
struct PlayerMetrics {
    let screen: Screen
    /// The YouTube video takes the cover's place, so the pages start below it.
    var video = false
    var poster = false

    private var w: CGFloat { screen.size.width }
    private var h: CGFloat { screen.size.height }

    /// From the tab bar to the bottom of the screen.
    var tabBarGap: CGFloat { max(screen.bottom - 8, 12) }

    var mini: CGRect {
        CGRect(x: 24, y: h - tabBarGap - Theme.barHeight - 12 - Theme.barHeight, width: w - 48, height: Theme.barHeight)
    }
    var miniCover: CGRect { CGRect(x: mini.minX + 8, y: mini.minY + 8, width: 48, height: 48) }
    var fullCover: CGRect { CGRect(x: 0, y: 0, width: w, height: poster ? w * 1.22 : h * 0.63) }
    /// The small cover at the top of the lyrics and the queue.
    var pageCover: CGRect { CGRect(x: 36, y: screen.top + 28, width: 60, height: 60) }
    var videoFrame: CGRect { CGRect(x: 0, y: screen.top + 26, width: w, height: w * 9 / 16) }

    var songRowTop: CGFloat { h * 0.585 }
    /// Title row, then 16, then the seek bar.
    var seekTop: CGFloat { songRowTop + 48 + 16 }
    /// On the lyrics and the queue the controls sit lower. Poster has them only there.
    var pageSeekTop: CGFloat { h * 0.708 - 14 }
    func controlsTop(page: CGFloat) -> CGFloat { mix(poster ? pageSeekTop : seekTop, pageSeekTop, page) }
    var deckHeight: CGFloat { 53 + screen.bottom * 0.6 }
    var pageHeaderBottom: CGFloat { video ? videoFrame.maxY + 76 : pageCover.maxY + 10 }

    /// Mochy's unit for the transport buttons.
    var unit: CGFloat { min(max(w / 1172, 0.18), 0.42) }

    /// The cover's place: `open` runs from mini to full, `page` from full to the page header.
    func cover(open: CGFloat, page: CGFloat) -> CGRect {
        miniCover.mixed(with: fullCover.mixed(with: pageCover, page), open)
    }
}

extension CGRect {
    func mixed(with other: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: mix(minX, other.minX, t), y: mix(minY, other.minY, t),
               width: mix(width, other.width, t), height: mix(height, other.height, t))
    }
}
