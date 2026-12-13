import CoreGraphics
import Foundation

public enum RegionMath {
    /// 归一化区域（相对窗口，左上角原点）转换为全局屏幕坐标。
    public static func globalRect(for region: NormalizedRect, in windowFrame: CGRect) -> CGRect {
        CGRect(x: windowFrame.minX + region.x * windowFrame.width,
               y: windowFrame.minY + region.y * windowFrame.height,
               width: region.width * windowFrame.width,
               height: region.height * windowFrame.height)
    }

    /// 全局坐标矩形转换为相对窗口的归一化区域。
    public static func normalize(_ rect: CGRect, in windowFrame: CGRect) -> NormalizedRect {
        guard windowFrame.width > 1, windowFrame.height > 1 else {
            return NormalizedRect(x: 0, y: 0, width: 0, height: 0)
        }
        let x = (rect.minX - windowFrame.minX) / windowFrame.width
        let y = (rect.minY - windowFrame.minY) / windowFrame.height
        let w = rect.width / windowFrame.width
        let h = rect.height / windowFrame.height
        return NormalizedRect(x: x, y: y, width: w, height: h)
    }

    public static func contains(point: CGPoint, region: NormalizedRect, in windowFrame: CGRect, margin: CGFloat = 0) -> Bool {
        let rect = globalRect(for: region, in: windowFrame).insetBy(dx: margin, dy: margin)
        guard rect.width > 0, rect.height > 0 else { return false }
        return point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }

    public static func isValid(_ region: NormalizedRect) -> Bool {
        region.x >= 0 && region.y >= 0 &&
        region.width >= 0.02 && region.height >= 0.02 &&
        region.x + region.width <= 1.0001 && region.y + region.height <= 1.0001
    }
}
