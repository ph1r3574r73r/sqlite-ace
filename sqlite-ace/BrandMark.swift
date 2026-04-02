//
//  BrandMark.swift
//  sqlite-ace
//
//  `BrandLogo` is a remixed mark (hue/teal treatment + “SQLite” ribbon + rim) derived from
//  Sequel Ace’s open-source icon (MIT). See scripts/render_distinct_icon.swift to regenerate.
//

import SwiftUI

struct BrandMarkView: View {
    var size: CGFloat = 112

    var body: some View {
        Image("BrandLogo")
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .shadow(color: Color(red: 0.1, green: 0.45, blue: 0.52).opacity(0.35), radius: size * 0.06, y: size * 0.025)
            .accessibilityLabel("SQLite Ace")
    }
}

#Preview {
    BrandMarkView()
        .padding(40)
}
