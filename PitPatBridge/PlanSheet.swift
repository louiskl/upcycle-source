// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import UserNotifications

/// Training plan: set one up (goal, sessions a week, days, time, reminders) or follow the running one
/// (next session with Start, the four weeks with what's done). Plans are Pro; the setup and week 1 are
/// visible to everyone, so the rider sees what they'd get.
struct PlanSheet: View {
    @ObservedObject var store: ProStore
    /// Start this workout now (closes the sheet; the start tab runs the countdown).
    let onStart: (TrainingProgram) -> Void

    @State private var plan = TrainingPlan.load()
    @State private var rides: [Ride] = []
    @State private var showPaywall = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let plan { running(plan) } else { PlanSetup(store: store, showPaywall: $showPaywall) { plan = $0 } }
            }
            .background(UC.ground)
            .navigationTitle("Trainingsplan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .plan) }
        .task { rides = await Task.detached(priority: .userInitiated) { RideStore.all() }.value }
    }

    // MARK: - Running plan

    private func running(_ plan: TrainingPlan) -> some View {
        let p = plan.progress(rides)
        return VStack(alignment: .leading, spacing: UC.Space.s4) {
            HStack(spacing: UC.Space.s4) {
                UCProgressRing(progress: Double(p.doneCount) / Double(max(1, p.total)), value: "\(p.doneCount)/\(p.total)",
                               label: "EINHEITEN", size: 92)
                VStack(alignment: .leading, spacing: 2) {
                    Text(OnboardingView.aimTitle(plan.aim)).font(UC.caption).foregroundStyle(UC.inkMuted)
                    Text(p.finished ? "Plan geschafft!" : "Woche \(min(p.week, TrainingPlan.weeks)) von \(TrainingPlan.weeks)")
                        .font(UC.display(32)).foregroundStyle(UC.ink)
                    Text("\(plan.perWeek)× pro Woche").font(UC.caption).foregroundStyle(UC.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .ucCard(UC.Radius.lg)

            if let next = p.next, let program = TrainingPlan.program(plan.sessions(week: next.week)[next.index]) {
                VStack(alignment: .leading, spacing: UC.Space.s3) {
                    Text(next.week > p.week ? "Nächste Einheit · Woche \(next.week)" : "Nächste Einheit").font(UC.caption).foregroundStyle(UC.lime)
                    HStack(alignment: .firstTextBaseline) {
                        Text(program.name).font(UC.display(28)).foregroundStyle(UC.ink)
                        Spacer()
                        Text("\(program.totalSeconds / 60) min").font(UC.display(20, .bold)).foregroundStyle(UC.inkMuted)
                    }
                    Text(program.detail).font(UC.caption).foregroundStyle(UC.inkMuted)
                    WorkoutShape(program: program).frame(height: 44)
                    Button { dismiss(); onStart(program) } label: {
                        Label("Jetzt starten", glyph: "play.fill", size: 18).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(UCPrimaryButtonStyle())
                }
                .ucCard(UC.Radius.lg)
                .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(UC.lime.opacity(0.4)))
            }

            ForEach(1...TrainingPlan.weeks, id: \.self) { w in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Woche \(w)").font(UC.headline).foregroundStyle(w == p.week ? UC.lime : UC.ink)
                    ForEach(Array(plan.sessions(week: w).enumerated()), id: \.offset) { i, id in
                        let done = p.done[w - 1][i]
                        let missed = !done && w < p.week
                        HStack(spacing: UC.Space.s3) {
                            ZStack {
                                Circle().fill(done ? UC.lime : UC.surfaceRaised)
                                if done { UCIcon(name: "check", size: 14).foregroundStyle(Color.black) }
                            }
                            .frame(width: 26, height: 26)
                            Text(TrainingPlan.program(id)?.name ?? id).font(.subheadline.weight(.semibold))
                                .foregroundStyle(missed ? UC.inkFaint : UC.ink).strikethrough(missed)
                            Spacer()
                            Text("\((TrainingPlan.program(id)?.totalSeconds ?? 0) / 60) min").font(UC.caption).monospacedDigit()
                                .foregroundStyle(UC.inkMuted)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .ucCard(UC.Radius.lg)
                .opacity(w < p.week && !p.done[w - 1].contains(false) ? 0.7 : 1)
            }

            PlanReminderCard(plan: Binding(get: { plan }, set: { self.plan = $0; $0.save() }))

            Button(role: .destructive) { TrainingPlan.end(); withAnimation { self.plan = nil } } label: {
                Text("Plan beenden").frame(maxWidth: .infinity)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(UC.Metric.heart).padding(.vertical, UC.Space.s3)
        }
        .padding(UC.Space.s4)
    }
}

/// The setup: goal (pre-filled from the onboarding), sessions a week, days and time, reminders, week 1 preview.
private struct PlanSetup: View {
    @ObservedObject var store: ProStore
    @Binding var showPaywall: Bool
    let onCreate: (TrainingPlan) -> Void

    @State private var aim = UserDefaults.standard.string(forKey: "riderAim").flatMap { $0.isEmpty ? nil : $0 } ?? "fit"
    @State private var perWeek = min(4, max(1, UserDefaults.standard.object(forKey: "weeklyGoal") as? Int ?? 3))
    @State private var days: Set<Int> = []
    @State private var time = Calendar.current.date(from: DateComponents(hour: 18)) ?? .now
    @State private var reminders = true

    private let weekdays = [2, 3, 4, 5, 6, 7, 1]   // Mon … Sun

    var body: some View {
        let preview = TrainingPlan(aim: aim, perWeek: perWeek, start: TrainingPlan.weekStart())
        VStack(alignment: .leading, spacing: UC.Space.s4) {
            VStack(alignment: .leading, spacing: 6) {
                Text("4 Wochen für dein Ziel").font(UC.display(34)).foregroundStyle(UC.ink)
                Text("Ein Plan mit festen Trainingstagen. Upcycle zählt jedes Training mit und erinnert dich.")
                    .font(UC.body).foregroundStyle(UC.inkMuted).fixedSize(horizontal: false, vertical: true)
            }

            section("Ziel") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(["lose", "fit", "race", "fun"], id: \.self) { a in
                        chip(OnboardingView.aimTitle(a), on: aim == a) { aim = a }
                    }
                }
            }

            section("Einheiten pro Woche") {
                HStack(spacing: 8) {
                    ForEach(1...4, id: \.self) { n in chip("\(n)", on: perWeek == n) { perWeek = n } }
                }
            }

            section("Deine Trainingstage") {
                HStack(spacing: 6) {
                    ForEach(weekdays, id: \.self) { d in
                        let on = days.contains(d)
                        Button { if on { days.remove(d) } else { days.insert(d) } } label: {
                            Text(Calendar.current.veryShortStandaloneWeekdaySymbols[d - 1])
                                .font(.subheadline.weight(.bold)).foregroundStyle(on ? UC.lime : UC.ink)
                                .frame(maxWidth: .infinity).frame(height: 40)
                                .background(on ? UC.limeSoft : UC.surface, in: Circle())
                                .overlay(Circle().strokeBorder(on ? UC.lime : UC.line, lineWidth: on ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Toggle(isOn: $reminders) { Text("Erinnern um").font(.subheadline.weight(.semibold)) }
                        .tint(UC.lime).fixedSize()
                    Spacer()
                    DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden()
                        .disabled(!reminders)
                }
            }

            section("Woche 1") {
                ForEach(preview.sessions(week: 1), id: \.self) { id in
                    if let p = TrainingPlan.program(id) {
                        HStack {
                            Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(UC.ink)
                            Spacer()
                            Text("\(p.totalSeconds / 60) min").font(UC.caption).foregroundStyle(UC.inkMuted)
                        }
                    }
                }
                Text("Danach jede Woche etwas mehr – bis zu deinem Ziel.").font(UC.caption).foregroundStyle(UC.inkMuted)
            }

            Button {
                guard store.isPro else { showPaywall = true; return }
                let c = Calendar.current.dateComponents([.hour, .minute], from: time)
                let plan = TrainingPlan(aim: aim, perWeek: perWeek, start: TrainingPlan.weekStart(), days: days.sorted(),
                                        hour: c.hour ?? 18, minute: c.minute ?? 0, reminders: reminders && !days.isEmpty)
                if plan.reminders {
                    Task {
                        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                        plan.save()
                    }
                } else {
                    plan.save()
                }
                withAnimation(.spring) { onCreate(plan) }
            } label: {
                Group {
                    if store.isPro { Text("Plan starten") }
                    else if store.canStartTrial { Text("Mit \(ProStore.trialDays) Tagen gratis starten") }
                    else { Text("Mit Pro starten") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(UCPrimaryButtonStyle())
            .sensoryFeedback(.selection, trigger: aim + "\(perWeek)\(days.count)")
        }
        .padding(UC.Space.s4)
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            Text(title).font(UC.caption.weight(.semibold)).foregroundStyle(UC.inkMuted)
            content()
        }
        .ucCard(UC.Radius.lg)
    }

    private func chip(_ title: LocalizedStringKey, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(on ? UC.lime : UC.ink)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(on ? UC.limeSoft : UC.surfaceRaised, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? UC.lime : UC.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain)
    }
}

/// Reminders on a running plan: on/off and time (days are fixed with the plan).
private struct PlanReminderCard: View {
    @Binding var plan: TrainingPlan

    var body: some View {
        let time = Binding<Date>(
            get: { Calendar.current.date(from: DateComponents(hour: plan.hour, minute: plan.minute)) ?? .now },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); plan.hour = c.hour ?? 18; plan.minute = c.minute ?? 0 })
        let days = plan.days.map { Calendar.current.shortStandaloneWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
        VStack(alignment: .leading, spacing: UC.Space.s2) {
            HStack {
                Toggle(isOn: $plan.reminders) { Text("Erinnerungen").font(.subheadline.weight(.semibold)) }.tint(UC.lime)
                    .disabled(plan.days.isEmpty)
            }
            if plan.reminders {
                HStack {
                    Text(days).font(UC.caption).foregroundStyle(UC.inkMuted)
                    Spacer()
                    DatePicker("", selection: time, displayedComponents: .hourAndMinute).labelsHidden()
                }
            } else if plan.days.isEmpty {
                Text("Keine Trainingstage gewählt.").font(UC.caption).foregroundStyle(UC.inkMuted)
            }
        }
        .ucCard(UC.Radius.lg)
    }
}

/// A workout's steps as a small bar chart (taller = harder), like the program cards.
struct WorkoutShape: View {
    let program: TrainingProgram

    var body: some View {
        let steps = program.steps
        let total = max(1, program.totalSeconds)
        let values = steps.map { $0.intensity ?? 0 }
        let lo = values.min() ?? 0, hi = max((values.max() ?? 1), lo + 1)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(UC.lime.opacity(0.35 + 0.65 * (values[i] - lo) / (hi - lo)))
                        .frame(width: max(2, geo.size.width * Double(s.seconds) / Double(total) - 1.5),
                               height: geo.size.height * (0.3 + 0.7 * (values[i] - lo) / (hi - lo)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
