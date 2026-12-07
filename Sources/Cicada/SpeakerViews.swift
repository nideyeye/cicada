import AppKit
import SwiftUI

enum SpeakerColor {
    private static let system: [Color] = [Color(nsColor: .systemBlue), Color(nsColor: .systemTeal), Color(nsColor: .systemPurple),
                                          Color(nsColor: .systemPink), Color(nsColor: .systemOrange), Color(nsColor: .systemGreen),
                                          Color(nsColor: .systemIndigo), Color(nsColor: .systemMint)]
    static func ink(_ n: Int) -> Color { system[(max(1, n) - 1) % system.count] }
}

private struct SpeakerNamesKey: EnvironmentKey { static let defaultValue: [Int: String] = [:] }
extension EnvironmentValues {
    var speakerNames: [Int: String] {
        get { self[SpeakerNamesKey.self] }
        set { self[SpeakerNamesKey.self] = newValue }
    }
}

struct SpeakerTag: View {
    let number: Int
    @Environment(\.speakerNames) private var names
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(SpeakerColor.ink(number)).frame(width: 6, height: 6)
            Text(SpeakerLabels.label(number, names)).font(.system(size: 11, weight: .semibold)).foregroundStyle(SpeakerColor.ink(number))
        }
    }
}

private struct RingBand: Shape {
    var start: CGFloat
    var sweep: CGFloat
    var thickness: CGFloat
    var caps: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(start, sweep) }
        set { start = newValue.first; sweep = newValue.second }
    }

    func path(in bounds: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let outer = min(bounds.width, bounds.height) / 2
        let inner = outer - thickness
        let mid = outer - thickness / 2
        func pt(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }
        let a0 = start - .pi / 2, a1 = start + sweep - .pi / 2
        p.move(to: pt(outer, a0))
        p.addArc(center: c, radius: outer, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        p.addLine(to: pt(inner, a1))
        p.addArc(center: c, radius: inner, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
        p.closeSubpath()
        if caps {
            for a in [a0, a1] {
                let m = pt(mid, a)
                p.addEllipse(in: CGRect(x: m.x - thickness / 2, y: m.y - thickness / 2, width: thickness, height: thickness))
            }
        }
        return p
    }
}

struct SpeakerTimePie: View {
    let slices: [SpeakerLabels.TimeSlice]
    var enter = true

    private let ringWidth: CGFloat = 13
    private let outer: CGFloat = 148
    private let hairline = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.12)
    private let unknownInk = Color(nsColor: .systemGray)
    private let ranks: [Color] = [Color(nsColor: .systemRed), Color(nsColor: .systemBlue), Color(nsColor: .systemGreen),
                                  Color(nsColor: .systemPurple), Color(nsColor: .systemOrange), Color(nsColor: .systemTeal),
                                  Color(nsColor: .systemPink), Color(nsColor: .systemIndigo), Color(nsColor: .systemBrown)]

    @State private var shown = true
    @State private var hovered: Int?
    @State private var ringPointer: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var total: Double { slices.reduce(0) { $0 + $1.seconds } }
    private var roundCaps: Bool { slices.count <= 5 }

    private struct Band {
        let slice: SpeakerLabels.TimeSlice
        let rank: Int
        let start: CGFloat
        let sweep: CGFloat
    }

    private var bands: [Band] {
        let mid = (outer - ringWidth) / 2
        let gap = slices.count > 1 ? (roundCaps ? CGFloat(ringWidth) + 2 : 2) / mid : 0
        var bands: [Band] = [], cursor: CGFloat = 0, rank = 0
        for slice in slices {
            let sweep = total > 0 ? CGFloat(slice.seconds / total) * 2 * .pi : 0
            bands.append(Band(slice: slice, rank: slice.kind == .unknown ? 0 : rank,
                              start: cursor + gap / 2, sweep: max(sweep - gap, 0)))
            cursor += sweep
            if slice.kind != .unknown { rank += 1 }
        }
        return bands
    }

    private func color(_ slice: SpeakerLabels.TimeSlice, rank: Int) -> Color {
        slice.kind == .unknown ? unknownInk : ranks[rank % ranks.count]
    }

    private func percent(_ seconds: Double) -> String {
        let p = total > 0 ? seconds / total * 100 : 0
        return p >= 10 ? "\(Int(p.rounded()))%" : String(format: "%.1f%%", p)
    }

    private func hover(_ i: Int?, on: Bool) {
        if on { hovered = i } else if hovered == i { hovered = nil }
    }

    private func bandIndex(at p: CGPoint) -> Int? {
        let dx = p.x - outer / 2, dy = p.y - outer / 2
        let r = (dx * dx + dy * dy).squareRoot()
        guard r >= outer / 2 - ringWidth - 1, r <= outer / 2 + 1 else { return nil }
        var a = atan2(dx, -dy)
        if a < 0 { a += 2 * .pi }
        let mid = (outer - ringWidth) / 2
        let gap = slices.count > 1 ? (roundCaps ? CGFloat(ringWidth) + 2 : 2) / mid : 0
        var cursor: CGFloat = 0
        for (i, slice) in slices.enumerated() {
            let sweep = total > 0 ? CGFloat(slice.seconds / total) * 2 * .pi : 0
            if a >= cursor + gap / 2, a <= cursor + sweep - gap / 2 { return i }
            cursor += sweep
        }
        return nil
    }

    @ViewBuilder
    private func menu(_ slice: SpeakerLabels.TimeSlice) -> some View {
        Button(L("复制姓名")) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(slice.label, forType: .string)
        }
        Button(L("复制为图片")) { copyPicture() }
    }

    private func copyPicture() {
        let view = SpeakerTimePie(slices: slices, enter: false)
            .padding(16).frame(width: 460).background(Color.white)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            ring
            legend
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairline, lineWidth: 1))
        .onAppear {
            guard enter, !reduceMotion else { return }
            shown = false
            DispatchQueue.main.async { shown = true }
        }
    }

    private func arcMidpoint(_ i: Int) -> CGPoint {
        var cursor: CGFloat = 0
        for (j, slice) in slices.enumerated() {
            let sweep = total > 0 ? CGFloat(slice.seconds / total) * 2 * .pi : 0
            if j == i {
                let a = cursor + sweep / 2 - .pi / 2
                let r = outer - ringWidth / 2
                return CGPoint(x: outer / 2 + r * cos(a), y: outer / 2 + r * sin(a))
            }
            cursor += sweep
        }
        return CGPoint(x: outer / 2, y: outer / 2)
    }

    private func tooltipAnchor(_ i: Int) -> CGPoint {
        if let c = ringPointer { return CGPoint(x: c.x + 12, y: c.y + 12) }
        let m = arcMidpoint(i)
        let dx = m.x - outer / 2, dy = m.y - outer / 2
        let d = (dx * dx + dy * dy).squareRoot()
        let ax = m.x + dx / d * 12, ay = m.y + dy / d * 12
        return CGPoint(x: ax - 50, y: ay - 12)
    }

    private var ring: some View {
        ZStack {
            ForEach(Array(bands.enumerated()), id: \.offset) { i, band in
                RingBand(start: band.start, sweep: shown ? band.sweep : 0, thickness: ringWidth, caps: roundCaps)
                    .foregroundStyle(color(band.slice, rank: band.rank))
                    .opacity(hovered == nil || hovered == i ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.15), value: hovered)
                    .animation(enter && !reduceMotion ? .easeOut(duration: 0.45).delay(Double(i) * 0.04) : nil, value: shown)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 4) {
                Text(TranscriptExport.clock(total)).font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(Palette.ink)
                Text("发言总计").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(width: outer, height: outer)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: slices)
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                ringPointer = p
                hovered = bandIndex(at: p)
            case .ended:
                ringPointer = nil
                hovered = nil
            }
        }
        .contextMenu {
            if let i = hovered, i < slices.count {
                menu(slices[i])
            } else {
                Button(L("复制为图片")) { copyPicture() }
            }
        }
        .overlay(alignment: .topLeading) {
            if let i = hovered, i < slices.count {
                tooltip(slices[i])
                    .fixedSize()
                    .offset(x: tooltipAnchor(i).x, y: tooltipAnchor(i).y)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(L("各说话人发言时长"))
    }

    private func tooltip(_ slice: SpeakerLabels.TimeSlice) -> some View {
        Text("\(slice.label) · \(TranscriptExport.clock(slice.seconds)) · \(percent(slice.seconds))")
            .font(.system(size: 12)).foregroundStyle(Palette.ink)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 1))
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(bands.enumerated()), id: \.offset) { i, band in
                legendRow(band, index: i)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func legendRow(_ band: Band, index i: Int) -> some View {
        let slice = band.slice
        return HStack(spacing: 8) {
            Circle().fill(color(slice, rank: band.rank)).frame(width: 8, height: 8)
                .onHover { hover(i, on: $0) }
            Text(slice.label).font(.system(size: 13)).foregroundStyle(Palette.ink).lineLimit(1)
            Spacer(minLength: 12)
            Text(percent(slice.seconds)).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                .monospacedDigit().frame(width: 48, alignment: .trailing)
            Text(TranscriptExport.clock(slice.seconds)).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                .monospacedDigit().frame(width: 56, alignment: .trailing)
        }
        .frame(height: 28)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 6).fill(hovered == i ? Color.black.opacity(0.05) : .clear))
        .onHover { hover(i, on: $0) }
        .contextMenu { menu(slice) }
        .animation(.easeInOut(duration: 0.15), value: hovered)
        .accessibilityLabel("\(slice.label)，\(spoken(slice.seconds))，占百分之\(Int((total > 0 ? slice.seconds / total * 100 : 0).rounded()))")
    }

    private func spoken(_ seconds: Double) -> String {
        let s = Int(seconds), m = s / 60
        return m > 0 ? "\(m)分\(s % 60)秒" : "\(s)秒"
    }
}

struct PlaceTag: View {
    let line: TranscriptLine
    var body: some View {
        Text(RecordList.place(line)).font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(line.via == "room" ? Palette.fill : .clear))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.line, lineWidth: line.via == "room" ? 0 : 1))
            .help(line.via == "room" ? L("会议室的麦克风听到的") : L("电脑里放出来的"))
    }
}

struct MeTag: View {
    var body: some View {
        HStack(spacing: 5) {
            Text("你").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accentInk)
            Text("同传").font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.accentInk)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.accent.opacity(0.45), lineWidth: 1))
        }
        .help(L("按住说话键说的，对方听到的是译文"))
    }
}

struct UnknownSpeakerTag: View {
    var body: some View {
        HStack(spacing: 5) {
            Circle().strokeBorder(Palette.tertiary, lineWidth: 1).frame(width: 6, height: 6)
            Text("未识别").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
        }
        .help(L("没认出是谁：太短，或和已知的声音都不像"))
    }
}

struct SpeakerStrip: View {
    @ObservedObject var model: AppModel
    let session: Session
    var editing: Binding<Int?>? = nil
    @State private var popover: Int?

    var body: some View {
        let numbered = SpeakerLabels.voiceNumbers(session)
        let numbers = numbered.isEmpty
            ? SpeakerLabels.singleVoice(session.lines).map { [$0: 1] } ?? [:]
            : numbered
        let names = SpeakerLabels.names(session)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                FlowLayout(spacing: 6) {
                    ForEach(numbers.sorted { $0.value < $1.value }, id: \.key) { voice, n in
                        let on = (editing?.wrappedValue ?? popover) == voice
                        Button {
                            if let editing { editing.wrappedValue = on ? nil : voice } else { popover = voice }
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(on ? Color.white : SpeakerColor.ink(n)).frame(width: 6, height: 6)
                                Text(SpeakerLabels.label(n, names)).font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(on ? Color.white : SpeakerColor.ink(n))
                            }
                            .fixedSize()
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(on ? SpeakerColor.ink(n) : SpeakerColor.ink(n).opacity(0.08)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(SpeakerLabels.guessed(session)[n].map { _ in L("Ling 从对话里认出，点一下可以改") } ?? L("改名字，或和别人合并"))
                        .popover(isPresented: Binding(get: { editing == nil && popover == voice }, set: { if !$0 { popover = nil } }), arrowEdge: .bottom) {
                            SpeakerEditor(model: model, namer: model.speakerNamer, sessionID: session.id, voice: voice) { popover = nil }
                        }
                    }
                }
                Spacer(minLength: 0)
                Button { model.settings.speakerVoices = false } label: {
                    Text("不准？关掉").font(.system(size: 11)).foregroundStyle(Palette.secondary).underline().fixedSize()
                }
                .buttonStyle(.plain)
                .frame(height: 22)
                .help(L("关掉说话人识别，记录里的名字一起收起"))
            }
            if let editing, let voice = editing.wrappedValue, numbers[voice] != nil {
                SpeakerEditor(model: model, namer: model.speakerNamer, sessionID: session.id, voice: voice, inline: true) {
                    editing.wrappedValue = nil
                    model.notesWindow.returnKeyboard()
                }
                .id(voice)
            }
        }
        .onAppear { model.speakerNamer.guess(session.id) }
    }
}

struct SpeakerEditor: View {
    @ObservedObject var model: AppModel
    @ObservedObject var namer: SpeakerNamer
    let sessionID: String
    let voice: Int
    var inline = false
    let close: () -> Void
    @State private var draft = ""
    @State private var allMerges = false
    @FocusState private var typing: Bool

    private var session: Session? { model.store.session(sessionID) }

    var body: some View {
        if let s = session,
           let n = SpeakerLabels.voiceNumbers(s)[voice]
            ?? (SpeakerLabels.singleVoice(s.lines) == voice ? 1 : nil) {
            let numbers = SpeakerLabels.voiceNumbers(s)
            let names = SpeakerLabels.names(s)
            let guess = SpeakerLabels.guessed(s)[n]
            let suggestion = model.speakerSuggestion(session: s.id, voice: voice)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(SpeakerColor.ink(n)).frame(width: 8, height: 8)
                    Text(SpeakerLabels.label(n, names)).font(.system(size: 14, weight: .bold))
                    Text("说了 \(s.lines.filter { $0.voice == voice }.count) 句").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                    Spacer()
                    if inline {
                        Button(action: close) {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                                .frame(width: 24, height: 24).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("收起").accessibilityLabel(L("收起"))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("是谁").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                    let picks = suggestions(s, names: names, number: n, guess: guess)
                    if !picks.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(picks, id: \.self) { name in
                                choice(name, dark: name == names[n]) {
                                    if inline { apply(s, guess, name) } else { draft = name }
                                }
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        TextField(L("输入名字"), text: $draft).textFieldStyle(.roundedBorder)
                            .focused($typing)
                            .onSubmit { apply(s, guess, draft) }
                            .onExitCommand { close() }
                        if inline, typing || draft != (names[n] ?? "") {
                            SoftButton(L("保存"), dark: true) { apply(s, guess, draft) }
                        }
                    }
                    if inline && typing {
                        Text("键盘暂时在这里，会议软件收不到 · 回车保存 · Esc 交还")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accentInk)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let guess {
                        HStack(alignment: .top, spacing: 8) {
                            Text(guess.evidence.isEmpty ? L("Ling 从对话里认出") : L("Ling 从对话里认出：\(guess.evidence)"))
                                .font(.system(size: 11)).foregroundStyle(Palette.tertiary).lineLimit(2)
                            Spacer(minLength: 6)
                            Button(L("不是 TA")) {
                                model.renameSpeaker(session: s.id, voice: voice, "")
                                close()
                            }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        }
                    } else if namer.busy.contains(s.id) {
                        Text("Ling 正在从对话里找名字…").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                    }
                }
                if let suggestion {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 13)).foregroundStyle(Palette.accentInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("声纹库：可能是 \(suggestion.name)（\(Int((suggestion.similarity * 100).rounded()))%）"))
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(L("声音像，但还不够确定。确认后，下次会议会直接认出。"))
                                .font(.system(size: 10)).foregroundStyle(Palette.tertiary)
                        }
                        Spacer(minLength: 6)
                        Button(L("是 TA")) {
                            model.acceptSpeakerSuggestion(session: s.id, voice: voice)
                            close()
                        }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accentInk)
                        Button(L("不是")) {
                            model.dismissSpeakerSuggestion(session: s.id, voice: voice)
                        }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.accentPale.opacity(0.55)))
                } else if let known = s.voiceProfiles?[String(voice)] {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 13)).foregroundStyle(Palette.accentInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("声纹库：\(known.name)"))
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(L("这次会议按这个声纹标的。认错了可以只断开本次，不会删掉声纹。"))
                                .font(.system(size: 10)).foregroundStyle(Palette.tertiary)
                        }
                        Spacer(minLength: 6)
                        Button(L("更新声纹")) {
                            model.rememberSpeaker(session: s.id, voice: voice, name: known.name)
                        }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        Button(L("不是 TA")) {
                            model.forgetSpeaker(session: s.id, voice: voice)
                        }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accentInk)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            model.rememberSpeaker(session: s.id, voice: voice, name: draft.isEmpty ? nil : draft)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "person.badge.plus").font(.system(size: 10))
                                Text(model.speakerMemoryBusy ? L("正在记住…") : L("记住这个声音"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(Palette.accentInk).padding(.horizontal, 9).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Palette.accentPale))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.speakerMemoryBusy)
                        .help(L("需要 3 句以上发言；声纹只保存在这台 Mac"))
                        Text(L("下次会议自动认出")).font(.system(size: 10)).foregroundStyle(Palette.tertiary)
                    }
                }
                let others = numbers.filter { $0.key != voice }.sorted { $0.value < $1.value }
                if !others.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("其实是同一个人").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(allMerges ? others : Array(others.prefix(3)), id: \.key) { other, on in
                                choice(L("并入 \(SpeakerLabels.label(on, names))")) {
                                    model.mergeSpeaker(session: s.id, voice, into: other)
                                    close()
                                }
                            }
                            if others.count > 3 && !allMerges {
                                choice(L("更多")) { allMerges = true }
                            }
                        }
                    }
                }
                if !inline {
                    HStack(spacing: 8) {
                        Spacer()
                        SoftButton(L("取消")) { close() }
                        SoftButton(L("完成"), dark: true) { apply(s, guess, draft) }
                    }
                }
            }
            .padding(inline ? 14 : 16)
            .frame(width: inline ? nil : 320)
            .frame(maxWidth: inline ? .infinity : nil, alignment: .leading)
            .background {
                if inline {
                    RoundedRectangle(cornerRadius: 14).fill(Color.white)
                        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line, lineWidth: 1))
                }
            }
            .onAppear { draft = names[n] ?? "" }
        }
    }

    private func choice(_ title: String, dark: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(dark ? Color.white : Palette.ink)
                .padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(dark ? Palette.ink : Color.white))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(dark ? Palette.ink : Palette.line, lineWidth: 1))
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func suggestions(_ s: Session, names: [Int: String], number: Int, guess: VoiceGuess?) -> [String] {
        let taken = Set(names.filter { $0.key != number }.values)
        var out: [String] = []
        if let g = s.voiceGuesses?[String(voice)]?.name ?? guess?.name { out.append(g) }
        for t in NoteTerm.people(s.notes?.terms ?? []) where !out.contains(t) && !taken.contains(t) { out.append(t) }
        if let mine = names[number], !out.contains(mine) { out.insert(mine, at: 0) }
        return Array(out.prefix(4))
    }

    private func apply(_ s: Session, _ guess: VoiceGuess?, _ typed: String) {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let guess, name == guess.name { model.renameSpeaker(session: s.id, voice: voice, nil) }
        else if s.voiceNames?[String(voice)] != nil || !name.isEmpty { model.renameSpeaker(session: s.id, voice: voice, name) }
        close()
    }
}

struct LineSpeakerPicker: View {
    let voices: [Int: Int]
    let current: Int?
    let nearby: [Int]
    let several: Bool
    let pick: (Int) -> Void
    @Environment(\.speakerNames) private var names

    var body: some View {
        let order = voices.keys.sorted { a, b in
            let ia = nearby.firstIndex(of: a) ?? Int.max, ib = nearby.firstIndex(of: b) ?? Int.max
            return ia != ib ? ia < ib : voices[a]! < voices[b]!
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(several ? "这段是谁说的" : "这句是谁说的").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
            FlowLayout(spacing: 6) {
                ForEach(order, id: \.self) { v in
                    let n = voices[v]!
                    Button { pick(v) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(SpeakerColor.ink(n)).frame(width: 6, height: 6)
                            Text(SpeakerLabels.label(n, names)).font(.system(size: 12, weight: .semibold)).foregroundStyle(SpeakerColor.ink(n))
                        }
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(v == current ? SpeakerColor.ink(n) : Palette.line, lineWidth: 1))
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct SpeakerUndoToast: View {
    @ObservedObject var model: AppModel
    let session: String?

    var body: some View {
        if let u = model.speakerUndo, u.session == session, !u.text.isEmpty {
            HStack(spacing: 14) {
                Text(u.text).font(.system(size: 13)).foregroundStyle(.white).lineLimit(2)
                Button("撤销") { model.undoSpeakerEdit() }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.accentPale)
            }
            .padding(.horizontal, 14).frame(minHeight: 38)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.ink).shadow(color: .black.opacity(0.2), radius: 12, y: 6))
            .padding(.bottom, 18)
            .transition(.opacity)
        }
    }
}

struct SpeakerPreview: View {
    @ObservedObject var model: AppModel
    let session: Session
    var body: some View {
        let numbers = SpeakerLabels.numbers(session)
        let starts = SpeakerLabels.runStarts(session.lines, numbers)
        VStack(alignment: .leading, spacing: 10) {
            if !numbers.isEmpty { SpeakerStrip(model: model, session: session) }
            ForEach(session.lines.prefix(12)) { l in
                VStack(alignment: .leading, spacing: 3) {
                    if !starts.contains(l.id) {
                    } else if l.speaker == "me" { MeTag() }
                    else if let n = numbers[l.id] { SpeakerTag(number: n) }
                    else if !numbers.isEmpty { UnknownSpeakerTag() }
                    Text(l.shown).font(.system(size: 13)).foregroundStyle(Palette.ink)
                }
            }
        }
        .padding(16)
    }
}
