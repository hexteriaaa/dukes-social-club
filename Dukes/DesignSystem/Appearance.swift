//
//  Appearance.swift
//  Dukes
//
//  Global UIKit appearance for navigation bars and the tab bar, so system
//  chrome matches the navy + serif brand. Call DukesAppearance.configure()
//  once at app launch.
//

import UIKit

enum DukesAppearance {

    static func configure() {
        configureNavigationBar()
        configureTabBar()
        configurePageControl()
    }

    // MARK: Colors (kept in sync with DukesTheme)

    private static let navy = UIColor(red: 0x07/255, green: 0x0F/255, blue: 0x43/255, alpha: 1)
    private static let cream = UIColor(red: 0xF5/255, green: 0xF3/255, blue: 0xEC/255, alpha: 1)
    private static let muted = UIColor(red: 0xAE/255, green: 0xB2/255, blue: 0xCE/255, alpha: 1)

    /// System serif ("New York") at a given size/weight.
    private static func serif(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    private static func configureNavigationBar() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = navy
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: cream,
            .font: serif(17, .medium),
        ]
        appearance.largeTitleTextAttributes = [
            .foregroundColor: cream,
            .font: serif(32, .regular),
        ]

        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
        UINavigationBar.appearance().tintColor = cream
    }

    private static func configureTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = navy
        appearance.shadowColor = UIColor.white.withAlphaComponent(0.08)

        for item in [appearance.stackedLayoutAppearance,
                     appearance.inlineLayoutAppearance,
                     appearance.compactInlineLayoutAppearance] {
            item.normal.iconColor = muted
            item.normal.titleTextAttributes = [.foregroundColor: muted]
            item.selected.iconColor = cream
            item.selected.titleTextAttributes = [.foregroundColor: cream]
        }

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    private static func configurePageControl() {
        UIPageControl.appearance().currentPageIndicatorTintColor = cream
        UIPageControl.appearance().pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.3)
    }
}
