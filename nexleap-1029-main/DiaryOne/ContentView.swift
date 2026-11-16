//
//  ContentView.swift
//  DiaryOne
//
//  Created by Gordon Hsing on 2026/8/31.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        DiaryOneProductRootView(
            configuration: .archiveBacked(storageNamespace: "DiaryOne")
        )
    }
}

#Preview {
    ContentView()
}
