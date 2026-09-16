//
//  TopViewController.swift
//  Dukes
//
//  Finds the frontmost view controller so UIKit-based sheets (Stripe's
//  PaymentSheet) can be presented from SwiftUI.
//

import UIKit

extension UIApplication {
    /// The topmost presented view controller in the active foreground scene.
    var topmostViewController: UIViewController? {
        let scene = connectedScenes
            .first { $0.activationState == .foregroundActive } as? UIWindowScene
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
