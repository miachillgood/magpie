//
//  SceneDrawings.swift
//  SnapLingo
//
//  每一类场景在「这周」桌面上放哪件小物件
//

import SwiftUI

extension SceneType {
    /// 这一类场景用哪张小物件
    var drawing: String {
        switch self {
        case .restaurant: "PickleMug"
        case .shopping:   "PickleMilk"
        case .transport:  "PickleBus"
        case .signage:    "PickleSign"
        case .housing:    "PickleLamp"
        case .campus:     "PickleGlasses"
        case .medical:    "PickleApple"
        case .bank:       "PickleReceipt"
        case .sports:     "PickleShoe"
        case .leisure:    "PickleTicket"
        case .tech:       "PicklePhone"
        case .general:    "PickleSock"
        }
    }

    /// 物件在桌上的大小（设计稿 390pt 宽）
    var drawingSize: CGSize {
        switch self {
        case .restaurant: CGSize(width: 58, height: 58)
        case .shopping:   CGSize(width: 54, height: 92)
        case .transport:  CGSize(width: 66, height: 67)
        case .signage:    CGSize(width: 66, height: 67)
        case .housing:    CGSize(width: 78, height: 103)
        case .campus:     CGSize(width: 74, height: 48)
        case .medical:    CGSize(width: 54, height: 59)
        case .bank:       CGSize(width: 78, height: 56)
        case .sports:     CGSize(width: 72, height: 58)
        case .leisure:    CGSize(width: 62, height: 63)
        case .tech:       CGSize(width: 62, height: 63)
        case .general:    CGSize(width: 54, height: 92)
        }
    }
}
