//
//  MochimoSpec.swift
//  Mochimo
//
//  LeeoKit 계약. 피드백·법적 링크·수익모델을 한곳에서 선언한다.
//

import Foundation
import LeeoKit

enum MochimoSpec: LeeoAppSpec {
    /// 메일 제목·만족도 안내·페이월에 나가는 이름. 스토어 이름과 같게 언어별로.
    /// (FeedbackHub는 `appIdentifier`로 앱을 가르므로 이 값이 바뀌어도 모이는 곳은 같다)
    static let appName = String(localized: "모찌모")
    static let developerEmail = "leeo@kakao.com"
    /// 위젯과 나눠 쓰는 기록 — 백업 금고가 함께 떠 둔다.
    static let appGroups = ["group.com.leeo.ReboundJournal"]

    /// ⚠️ appIdentifier 는 FeedbackHub 에 쌓인 피드백·사용 통계와의 계약이다. 바꾸지 않는다.
    static let feedback = LeeoFeedbackConfig(
        containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
        appIdentifier: "com.leeo.ReboundJournal"
    )

    /// App Store 숫자 ID — 리뷰 딥링크, 공유 링크(`AppConfig.appStoreURL`).
    static let appStoreID: String? = "6450388408"

    /// ⚠️ 개인정보 처리방침 주소는 App Store Connect 에 등록한 것과 같아야 한다.
    ///    페이지 원본은 레포의 `docs/` (GitHub Pages, main 브랜치 /docs).
    static let legal = LeeoLegalConfig(
        privacyURL: URL(string: "https://m1zz.github.io/Rebound-Journal/privacy.html")!,
        supportURL: URL(string: "https://m1zz.github.io/Rebound-Journal/")!,
        // 계정을 만들지 않는다. 기록은 기기와 사용자의 iCloud 에만 있다.
        createsAccounts: false,
        marketingURL: URL(string: "https://m1zz.github.io/Rebound-Journal/")!
    )

    /// 베타 테스터 모집 — 의견을 보냈거나 10번 넘게 연 사람에게만 제안 창(한 번)과 설정의 줄이 보인다.
    /// 링크는 App Store Connect > TestFlight > 외부 그룹 "테스터" 의 공개 링크(최대 20명)다.
    static let beta: LeeoBetaConfig? = LeeoBetaConfig(
        testFlightURL: URL(string: "https://testflight.apple.com/join/cvhpwznD")!)

    /// 페이월 퍼널(노출·게이트·구매 시도·완료·복원)을 FeedbackHub 사용 통계로 보낸다.
    /// app_open 자동 전송도 통계 끄기를 따른다.
    static var sendsDailyAppOpen: Bool { UsageReporting.isEnabled }
    /// 이벤트 이름만 올라가고 기록 내용은 나가지 않는다 (`UsageReporting` 과 같은 저장소).
    /// 설정에서 통계를 끄면 이것도 멈춘다 (`OptOutAwareAnalytics`).
    static let analytics: any LeeoAnalytics = OptOutAwareAnalytics()

    /// 평생 이용권 상품 ID (비소모성).
    /// ⚠️ App Store Connect·구매자 영수증과의 계약이다. 한 번 팔기 시작하면 바꾸지 않는다.
    static let proProductID = "com.leeo.ReboundJournal.pro"

    /// 자동 갱신 구독 (구독 그룹 "모찌모 프로"). 연간이 그룹 레벨 1, 월간이 2.
    /// 평생 이용권과 **같은 프로**를 연다. 구독 전용 기능은 없다.
    /// ⚠️ 상품 ID 는 App Store Connect 와의 계약이다. 바꾸지 않는다.
    static let yearlyProductID = "com.leeo.ReboundJournal.pro.yearly"
    static let monthlyProductID = "com.leeo.ReboundJournal.pro.monthly"

    /// 결제 화면에 보이는 순서. 맨 앞이 처음 골라져 있다 — 평생 이용권을 앞세운다.
    static let productIDs = [proProductID, yearlyProductID, monthlyProductID]

    /// 구독을 팔면 이용약관 링크가 심사 필수다. 따로 쓴 약관이 없어 Apple 표준 약관(EULA)을 건다.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// 프로 선물 상품 ID — 소모성. 받는 사람은 평생 이용권(`proProductID`)을 산 것과 같아진다.
    /// ⚠️ `productIDs` · `entitlementIDs` 에 넣지 않는다. 넣으면 선물을 산 사람 자신이 프로가 된다.
    static let giftProductID = "com.leeo.ReboundJournal.gift.pro"

    /// 구독 선물 상품 ID — 소모성. 받는 사람은 그 구독의 무료 기간(1개월 · 1년)을 App Store 오퍼 코드로 받는다.
    /// 값은 같은 구독보다 20% 싸다(2026-12-15 결정). ⚠️ 이것도 `productIDs` · `entitlementIDs` 에 넣지 않는다.
    static let monthlyGiftProductID = "com.leeo.ReboundJournal.gift.pro.monthly"
    static let yearlyGiftProductID = "com.leeo.ReboundJournal.gift.pro.yearly"

    /// 팁(개발자 응원하기) 상품 ID — 소모성, 작은 것부터. 아무것도 열지 않는다.
    /// ⚠️ `productIDs` · `entitlementIDs` 에 넣지 않는다. 넣으면 팁을 낸 사람이 프로가 된다.
    static let tipProductIDs = [
        "com.leeo.ReboundJournal.tip.small",
        "com.leeo.ReboundJournal.tip.medium",
        "com.leeo.ReboundJournal.tip.large"
    ]

    /// 수익모델 — 무료로 쓰다가 **한 번 사서 평생**, 또는 **월 · 연 구독**. 셋 다 같은 프로를 연다
    /// (entitlementIDs = 판매 상품 전체). 근거는 `docs/BUSINESS.md`.
    ///
    /// 게이트 키는 `ProFeature.rawValue` 와 같다.
    ///  - goal: 무료로 품을 수 있는 목표 수. '새 목표 적기'에서만 따진다. 대화 중에 스스로
    ///    쪼갠 목표는 개수에 들어가지만 막지 않는다 — 대화 한가운데 페이월을 띄우지 않는다.
    ///  - pebbleSkin / export: 프로 전용.
    static let monetization = LeeoMonetization.freemiumSubscription(
        LeeoSubscriptionConfig(
            productIDs: productIDs,
            termsURL: termsURL,
            gate: LeeoGatePolicy(
                freeLimits: [ProFeature.moreGoals.rawValue: ProFeature.freeGoalLimit],
                proOnly: [ProFeature.pebbleSkin.rawValue, ProFeature.export.rawValue, ProFeature.monthReview.rawValue],
                warnWhenRemaining: 1
            ),
            // 위젯과 같은 앱 그룹. 오프라인에서도 마지막으로 확인한 권한으로 곧바로 연다.
            cacheSuiteName: PebbleSnapshot.appGroup,
            // 프로 선물하기. 보내는 사람은 소모성 선물 상품을 사고, 받는 사람은 평생 이용권을 산 것과 같아진다.
            // 선물 기록은 피드백과 같은 허브 컨테이너의 공개 DB 에 둔다. entitlements 에 이미 있다.
            gift: LeeoGiftConfig(
                productID: giftProductID,
                grantsProductID: proProductID,
                containerIdentifier: "iCloud.com.Ysoup.FeedbackHub"
            ),
            // 구독 선물(프로 1개월 · 1년). 오퍼 코드 묶음 열쇠는 저절로 "<번들>#<구독 상품 ID>" 다.
            moreGifts: [
                LeeoGiftConfig(productID: monthlyGiftProductID, grantsProductID: monthlyProductID,
                               containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
                               sellsGifts: true, term: .month),
                LeeoGiftConfig(productID: yearlyGiftProductID, grantsProductID: yearlyProductID,
                               containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
                               sellsGifts: true, term: .year),
            ],
            // 이미 프로를 가진 사람이 조금 더 내고 싶을 때. 상품 불러오기·결제 갱신은 LeeoStore 가 한다.
            tipJar: LeeoTipJarConfig(productIDs: tipProductIDs)
        )
    )
}
