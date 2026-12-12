//
//  View+If.swift
//  uiexperiment
//
//  Created by Ken Chung on 14/3/2021.
//

import SwiftUI
import UIKit

extension View {
    @ViewBuilder
    func `if`<Transform: View>(_ condition: Bool, transform: (Self) -> Transform) -> some View {
        if condition { transform(self) } else { self }
    }
}

extension View {
    /// Liquid Glass chrome on iOS 26+, opaque fallback background before that.
    /// Every glass call stays behind #available: deployment target is iOS 16.x.
    @ViewBuilder
    func chromeGlass<S: Shape, B: View>(fallback: B, shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(fallback)
        }
    }

    func chromeGlassCapsule(fallback: Color) -> some View {
        chromeGlass(fallback: fallback, shape: Capsule())
    }

    func chromeGlassRect(fallback: Color) -> some View {
        chromeGlass(fallback: fallback, shape: Rectangle())
    }

    func chromeGlassRounded(_ radius: CGFloat, fallback: Color) -> some View {
        chromeGlass(
            fallback: fallback,
            shape: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Floating pill for the 50pt activity rail. Outer frame is untouched (MainScene /
    /// RegularSidebar width math assumes ACTIVITY_BAR_WIDTH); the glass pill is inset
    /// inside the background. Fallback fills the rail opaquely as before.
    @ViewBuilder
    func activityBarGlassBackground(fallback: Color) -> some View {
        if #available(iOS 26.0, *) {
            background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .glassEffect(
                        .regular,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 3)
            }
        } else {
            background(fallback)
        }
    }
}

/// User-picked wallpaper shown behind the chrome (sidebar/activity/status).
/// The editor canvas keeps its theme background for readability; glass
/// chrome then refracts the image instead of a flat color.
final class WallpaperStore: ObservableObject {
    static let shared = WallpaperStore()

    @Published private(set) var image: UIImage?
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "wallpaper.enabled") }
    }
    @Published var dim: Double {
        didSet { UserDefaults.standard.set(dim, forKey: "wallpaper.dim") }
    }

    var isActive: Bool { enabled && image != nil }

    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("wallpaper.jpg")
    }

    private init() {
        let storedDim = UserDefaults.standard.double(forKey: "wallpaper.dim")
        enabled = UserDefaults.standard.bool(forKey: "wallpaper.enabled")
        dim = storedDim > 0 ? storedDim : 0.35
        if let data = try? Data(contentsOf: Self.fileURL) {
            image = UIImage(data: data)
        }
    }

    func setImage(_ uiImage: UIImage) {
        image = uiImage
        if let data = uiImage.jpegData(compressionQuality: 0.85) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
        enabled = true
    }

    func clearImage() {
        image = nil
        try? FileManager.default.removeItem(at: Self.fileURL)
    }
}
