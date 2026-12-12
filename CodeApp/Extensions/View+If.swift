//
//  View+If.swift
//  uiexperiment
//
//  Created by Ken Chung on 14/3/2021.
//

import SwiftUI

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
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .glassEffect(
                        .regular,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
            }
        } else {
            background(fallback)
        }
    }
}
