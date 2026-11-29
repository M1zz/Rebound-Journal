//
//  AppConfig.swift
//  Mochimo
//
//  Created by hyunho lee on 2023/06/10.
//

import Foundation

/// 앱 밖으로 나가는 주소들.
enum AppConfig {
    /// 앱 공유 링크.
    static var appStoreURL: URL {
        URL(string: "https://apps.apple.com/app/id\(MochimoSpec.appStoreID ?? "")")!
    }
}
