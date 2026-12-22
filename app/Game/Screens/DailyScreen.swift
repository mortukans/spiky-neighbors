import SwiftUI

/// 20 Daily Garden. Day streak, best streak, month calendar with a plant on finished days, reward, Play today.
/// The board comes from the date seed (DayClock.seed, yyyymmdd): the same garden on every phone.
/// From day 3, after a won Daily Garden, Bramble asks once about a reminder (SCREENS.md).
struct DailyScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme

    /// The day the screen opened, so the calendar does not jump at midnight while it is open.
    @State private var now = Date()
    @State private var asksReminder = false

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let isDone = economy.isDailyDone(now: now)
        MetaScreenFrame(scene: "scene_grandma") {
            ScrollView {
                VStack(spacing: 14) {
                    MetaSpeaker(
                        image: isDone ? "hog_bramble_happy" : "hog_bramble_hello",
                        text: app.text(isDone ? "daily.come" : "daily.text")
                    )
                    MetaSign(title: app.text("daily.title"))
                    MetaCard {
                        VStack(spacing: 14) {
                            streaks
                            DailyCalendarGrid(month: month, monthName: monthName, week: app.text.list("daily.week"))
                            if asksReminder {
                                reminderQuestion
                            } else {
                                footer(isDone: isDone)
                            }
                        }
                    }
                }
                .padding(.horizontal, palette.side)
                .padding(.bottom, 24)
            }
        }
        .onAppear(perform: appear)
    }

    // MARK: Parts

    private var month: DailyCalendar.Month {
        return DailyCalendar.month(of: now, doneKeys: app.services.save.data.dailyDoneKeys)
    }

    private var monthName: String {
        let names = app.text.list("month")
        let name = names.indices.contains(month.month - 1) ? names[month.month - 1] : String(month.month)
        return "\(name) \(month.year)"
    }

    private var bestStreak: Int {
        let keys = app.services.save.data.dailyDoneKeys
        return max(app.progress.bestStreak, DailyCalendar.bestStreak(doneKeys: keys), economy.currentStreak(now: now))
    }

    private var streaks: some View {
        HStack(spacing: 12) {
            DailyStreakTile(image: "can", value: economy.currentStreak(now: now), label: app.text("daily.streak"))
            DailyStreakTile(image: "star_won", value: bestStreak, label: app.text("daily.best"))
        }
    }

    private var todaySpec: BoardSpec {
        return DailyCalendar.spec(seed: DayClock.seed(for: now)) ?? DailyCalendar.spec(for: now)
    }

    @ViewBuilder
    private func footer(isDone: Bool) -> some View {
        let palette = MetaPalette(theme: theme)
        let spec = todaySpec
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image("coin").resizable().scaledToFit().frame(width: 26, height: 26).accessibilityHidden(true)
                Text(app.text("daily.reward", ["n": String(app.rules.dailyCoins)]))
                    .font(theme.font(.display, size: 20))
                    .foregroundStyle(palette.ink)
            }
            .opacity(isDone ? 0.5 : 1)
            .accessibilityElement(children: .combine)
            Text(app.text(spec.k > 1 ? "daily.board.two" : "daily.board", ["n": String(spec.n)]))
                .font(theme.font(.body, size: 15))
                .foregroundStyle(palette.inkSoft)
            if isDone {
                Button(app.text("daily.done")) {}
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .paper))
                    .disabled(true)
                MetaNote(text: app.text("daily.come"))
            } else {
                Button(app.text("daily.play")) { play() }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 62, fontSize: 26))
            }
        }
    }

    private var reminderQuestion: some View {
        VStack(spacing: 12) {
            MetaSpeaker(image: "hog_bramble_smug", text: app.text("remind.ask"), size: 72)
            HStack(spacing: 10) {
                Button(app.text("remind.no")) { answerReminder(yes: false) }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .wood, height: 52, fontSize: 19))
                Button(app.text("remind.yes")) { answerReminder(yes: true) }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 52, fontSize: 19))
            }
        }
    }

    // MARK: Actions

    private func appear() {
        now = Date()
        let notifications = app.services.notifications
        notifications.title = app.text("remind.title")
        notifications.body = app.text("remind.body")
        // Only after a won Daily Garden, from day 3 (remote config reminders.askFromDay), once.
        asksReminder = economy.isDailyDone(now: now) && notifications.shouldOfferReminder(now: now)
        // Keep the saved best streak in step with the calendar.
        let best = bestStreak
        if best > app.progress.bestStreak {
            app.updateProgress { $0.bestStreak = best }
        }
    }

    private func play() {
        app.services.haptics.tap()
        app.services.analytics.log(.custom(name: "daily_start", params: [
            "seed": String(DayClock.seed(for: now)),
            "n": String(todaySpec.n),
            "k": String(todaySpec.k)
        ]))
        app.go(.play(.daily(seed: DayClock.seed(for: Date()))))
    }

    private func answerReminder(yes: Bool) {
        asksReminder = false
        let notifications = app.services.notifications
        if yes {
            Task { await notifications.turnOn() }
        } else {
            notifications.declineReminder()
        }
    }
}

/// One of the two tiles at the top: watering can and day streak, star and best streak.
private struct DailyStreakTile: View {
    @Environment(\.theme) private var theme
    let image: String
    let value: Int
    let label: String

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Image(image).resizable().scaledToFit().frame(width: 40, height: 40).accessibilityHidden(true)
                Text(String(value))
                    .font(theme.font(.display, size: 34))
                    .foregroundStyle(palette.ink)
                    .monospacedDigit()
            }
            Text(label)
                .font(theme.font(.bodyBold, size: 16))
                .foregroundStyle(palette.inkSoft)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.white.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.paperEdge, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
    }
}

/// The month: seven columns from Monday, a plant sticker on every finished day, today framed in honey.
struct DailyCalendarGrid: View {
    @Environment(\.theme) var theme
    let month: DailyCalendar.Month
    let monthName: String
    let week: [String]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 8) {
            Text(monthName)
                .font(theme.font(.display, size: 22))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(week.enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(theme.font(.display, size: 15))
                        .foregroundStyle(palette.inkSoft)
                        .accessibilityHidden(true)
                }
                ForEach(0..<month.leadingBlanks, id: \.self) { _ in
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                }
                ForEach(month.days, id: \.key) { day in
                    DailyDayCell(day: day)
                }
            }
        }
    }
}

private struct DailyDayCell: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    let day: DailyCalendar.Day

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let green = palette.color("green", .accent)
        let honey = palette.color("honey", .accent)
        ZStack {
            shape.fill(fill(palette))
            if day.isDone {
                Image(day.stamp.assetName).resizable().scaledToFit().padding(4)
            } else {
                Text(String(day.day))
                    .font(theme.font(.display, size: 16))
                    .foregroundStyle(day.isFuture ? palette.inkSoft.opacity(0.7) : palette.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(shape.strokeBorder(day.isToday ? honey : (day.isDone ? green.opacity(0.6) : palette.paperEdge.opacity(0.6)),
                                    lineWidth: day.isToday ? 3 : 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func fill(_ palette: MetaPalette) -> Color {
        if day.isDone { return palette.color("greenHi", .success).opacity(0.35) }
        if day.isToday { return palette.color("honeyHi", .accent).opacity(0.45) }
        return palette.white.opacity(day.isFuture ? 0.35 : 0.8)
    }

    private var label: String {
        var parts = [String(day.day)]
        if day.isToday { parts.append(app.text("daily.today")) }
        if day.isDone { parts.append(app.text("daily.finished") + ", " + app.text(day.stamp.nameKey)) }
        return parts.joined(separator: ", ")
    }
}
