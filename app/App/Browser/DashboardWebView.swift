// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  DashboardWebView.swift
//  Latchkey
//
//  F29: the dashboard's web view, without WebKit's form bar (‹ › ✓) above
//  the keyboard. On a phone it costs about 45 pt over the keyboard, and the
//  dashboard has one field on screen, so previous and next go nowhere.
//
//  WebKit's first responder is its private content view, but that view
//  asks its web view for the accessory (since iOS 13), and WKWebView's own
//  answer is the form bar. Answering nil here is public UIResponder API:
//  no private class names and no runtime class swap. A tap on the page
//  outside the field still blurs it, which is how the keyboard goes away
//  now that the bar's ✓ is gone (F29 §4.2).
//

import WebKit

final class DashboardWebView: WKWebView {
    /// `-UITestKeepFormBar`: L1's control, the bar as WebKit draws it.
    var keepsFormBar = false

#if canImport(UIKit)
    override var inputAccessoryView: UIView? {
        keepsFormBar ? super.inputAccessoryView : nil
    }
#endif
}
