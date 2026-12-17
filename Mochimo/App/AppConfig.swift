//
//  AppConfig.swift
//  Mochimo
//
//  Created by hyunho lee on 2023/06/10.
//

import Foundation
import LeeoKit

/// 앱 밖으로 나가는 주소들.
enum AppConfig {
    /// 앱 공유 링크. 친구가 보낸 링크로 받은 사람을 셀 수 있게 꼬리표가 붙는다.
    static var appStoreURL: URL {
        LeeoShareText.appStoreURL(appStoreID: MochimoSpec.appStoreID)!
    }
}
