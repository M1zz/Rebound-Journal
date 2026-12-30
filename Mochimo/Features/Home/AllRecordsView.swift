//
//  AllRecordsView.swift
//  Mochimo
//
//  남긴 기록 전부. 날짜순으로, 손대지 않고.
//
//  `지나온 길`은 주간 징검다리와 목표별로 **정리된** 화면이다. 정리는 보기 좋지만
//  "지금까지 내가 뭘 적었지?"를 훑는 데는 맞지 않는다. 앱이 골라서 보여주는 순간
//  훑는다는 행위 자체가 안 되기 때문이다.
//
//  그래서 여기서는 아무것도 솎아내지 않는다. 접어두지도, 최근 몇 개만 보여주지도
//  않는다. 다만 숫자로 세지는 않는다 — 몇 개 썼는지는 이 화면의 쓸모가 아니고,
//  그 순간 점수판이 된다 (§6).
//

import SwiftUI
import LeeoKit
import SwiftData

struct AllRecordsView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var journals: [JournalData]

    @State private var editing: JournalData?
    @State private var pendingDelete: JournalData?

    /// 열자마자 보여 줄 날. 모찌모가 꺼낸 기록을 보러 왔을 때 그날에서 시작한다.
    var focusDay: Date? = nil

    private var days: [RecordedDay] {
        ProgressObserver.allDays(journals: journals)
    }

    var body: some View {
        ZStack {
            PebbleTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if days.isEmpty {
                    empty
                } else {
                    ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 26, pinnedViews: [.sectionHeaders]) {
                            ForEach(days) { day in
                                Section {
                                    VStack(spacing: 10) {
                                        ForEach(day.entries, id: \.persistentModelID) { entry in
                                            row(entry)
                                                // 초점 이동: 한 기록을 고치는 동안 그 기록만 선명하다.
                                                .leeoFocus(editing?.persistentModelID == entry.persistentModelID, active: editing != nil)
                                        }
                                    }
                                } header: {
                                    dayHeader(day.day)
                                }
                            }
                            Color.clear.frame(height: 24)
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 8)
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        guard let focusDay else { return }
                        proxy.scrollTo(Calendar.current.startOfDay(for: focusDay), anchor: .top)
                    }
                    }
                }
            }
        }
        .sheet(item: $editing.droppingGone()) { record in
            EditRecordView(record: record)
                .arabicLayout()
        }
        .confirmationDialog(
            Phrasing.say("이 기록을 지울까요?", "이 기록을 지울까?"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("지우기", role: .destructive) {
                if let pendingDelete { delete(pendingDelete) }
                pendingDelete = nil
            }
            Button(Phrasing.say("그대로 둘게요", "그대로 둘게"), role: .cancel) { pendingDelete = nil }
        } message: {
            // 되돌릴 수 없다는 걸 미리 말한다. 여기 적힌 건 다시 쓰기 어려운 것들이다.
            Text(Phrasing.say("지우면 되돌릴 수 없어요.", "지우면 되돌릴 수 없어."))
        }
    }

    private func delete(_ record: JournalData) {
        // 확인창을 띄워 둔 사이 이미 지워진 기록이면(다른 창 · 동기화) 다시 건드리지 않는다.
        guard !record.isGone else { return }
        RecordPhotoCleanup.deletePhotos(of: record.id, in: modelContext)
        modelContext.delete(record)
        // 지운 것도 바로 내린다. 자동 저장에 맡기면 그 사이 앱이 꺼질 때 지운 기록이 다시 살아난다.
        modelContext.saveNow()
    }

    private var header: some View {
        HStack {
            Text("남긴 것들")
                .font(PebbleTheme.title(20))
                .foregroundStyle(PebbleTheme.ink)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(Text("닫기"))
        }
        .padding(.horizontal, 18)
        .padding(.top, PebbleTheme.sheetHeaderTop)
        .padding(.bottom, 4)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Spacer()
            PebbleView(mood: .resting, size: 110)
            Text(Phrasing.say("아직 남긴 게 없어요.", "아직 남긴 게 없어."))
                .font(PebbleTheme.body(16))
                .foregroundStyle(PebbleTheme.inkFaint)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// 날짜 머리. 스크롤 중에도 지금 보는 날이 어디인지 남아 있어야 한다.
    private func dayHeader(_ day: Date) -> some View {
        HStack {
            Text(title(for: day))
                .font(PebbleTheme.label(13))
                .foregroundStyle(PebbleTheme.inkSoft)
            Spacer()
        }
        .padding(.vertical, 6)
        .background(PebbleTheme.canvas)
    }

    private func row(_ entry: JournalData) -> some View {
        let review = text(entry.review)
        let plan = text(entry.nextPlan)
        let emotion = text(entry.emotionText)
        let goal = text(entry.subGoal) ?? text(entry.mainGoal) ?? String(localized: "적어둔 목표 없음")

        return SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    // 닿았는지는 점의 색으로만. 여기서도 붉은색을 쓰지 않는다 (§4).
                    Circle()
                        .fill(entry.isGoalInUnwrapped
                              ? PebbleTheme.key
                              : PebbleTheme.inkFaint.opacity(0.4))
                        .frame(width: 7, height: 7)

                    Text(goal)
                        .font(PebbleTheme.label(14))
                        .foregroundStyle(PebbleTheme.inkSoft)

                    Spacer()

                    if let emotion {
                        Text(emotion)
                            .font(PebbleTheme.label(12))
                            .foregroundStyle(PebbleTheme.inkFaint)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(PebbleTheme.surfaceMuted)
                            .clipShape(Capsule())
                    }

                    menu(for: entry)
                }

                if let review {
                    Text(review)
                        .font(PebbleTheme.body(16))
                        .foregroundStyle(PebbleTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let plan {
                    // 그때 스스로 정한 다음 걸음 (§6).
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "arrow.turn.down.right")
                            .flipsForRightToLeftLayoutDirection(true)
                            .font(.system(size: 10))
                            .foregroundStyle(PebbleTheme.key)
                            .padding(.top, 3)
                        Text(plan)
                            .font(PebbleTheme.body(14))
                            .foregroundStyle(PebbleTheme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let id = entry.id {
                    RecordPhotosView(recordID: id)
                }

                // 적힌 말이 하나도 없는 기록도 지우지 않는다. 그날 뭔가 있었다는
                // 사실 자체가 기록이다.
                if review == nil && plan == nil && entry.isGoalIn != nil {
                    Text(entry.isGoalInUnwrapped
                        ? Phrasing.say("했다고만 남겼어요.", "했다고만 남겼어.")
                        : Phrasing.say("남긴 말은 없어요.", "남긴 말은 없어."))
                        .font(PebbleTheme.body(15))
                        .foregroundStyle(PebbleTheme.inkFaint)
                }
            }
        }
        // 길게 눌러도 같은 메뉴가 뜬다. 작은 점 세 개를 못 찾는 사람이 있다.
        .contextMenu {
            editButton(entry)
            deleteButton(entry)
        }
    }

    /// 기록마다의 손보기 메뉴.
    private func menu(for entry: JournalData) -> some View {
        Menu {
            editButton(entry)
            deleteButton(entry)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PebbleTheme.inkFaint)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("더 보기"))
    }

    private func editButton(_ entry: JournalData) -> some View {
        Button {
            editing = entry
        } label: {
            Label("고치기", systemImage: "pencil")
        }
    }

    private func deleteButton(_ entry: JournalData) -> some View {
        Button(role: .destructive) {
            pendingDelete = entry
        } label: {
            Label("지우기", systemImage: "trash")
        }
    }

    private func text(_ value: String?) -> String? {
        guard let value else { return nil }
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "오늘") }
        if calendar.isDateInYesterday(day) { return String(localized: "어제") }

        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate(
            calendar.isDate(day, equalTo: Date(), toGranularity: .year) ? "MMMdEEEE" : "yMMMd"
        )
        return formatter.string(from: day)
    }
}
