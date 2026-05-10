//
//  PosienaApp.swift
//  Posiena
//
//  Created by Marwan Al Masri on 03.05.26.
//

import SwiftUI

@main
struct PosienaApp: App {
    @StateObject private var photoStore = PhotoStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(photoStore)
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            CameraTab()
                .tabItem { Label("Camera", systemImage: "camera") }
            GalleryTab()
                .tabItem { Label("Gallery", systemImage: "photo.on.rectangle") }
            SettingsTab()
                .tabItem { Label("Settings", systemImage: "gear") }
        }
    }
}
