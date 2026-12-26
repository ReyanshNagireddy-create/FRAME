import ComposableArchitecture
import SwiftUI

/// FRAME's virtual cinema: the seat chart, then the 3D auditorium.
///
/// The film's official trailer is projected onto the 3D screen when FRAME may play it directly
/// (`TrailerSourceResolver`): a texture on the screen itself (`VideoMaterial`), in true perspective
/// from every seat, staying on the screen when the viewer looks away and playing on through seat
/// changes. When nothing can be projected, the screen itself says why (`CinemaScreenCard`), with
/// Watch on YouTube (or Retry) and Return to Movie, as tap targets on the screen and as controls
/// below it. The auditorium never gives way to a full-screen player.
struct VirtualCinemaView: View {
    @Bindable var store: StoreOf<VirtualCinemaFeature>
    @State private var controlsVisible = true
    /// Bumped by every interaction; the controls hide a few seconds after the last one.
    @State private var interaction = 0
    /// Where the screen's 16:9 area appears in the 3D view (for the card's tap targets).
    @State private var screenRect: CGRect?
    /// Plays the projected trailer onto the 3D screen.
    @State private var projector = CinemaPlaybackService()
    /// The card on the screen when nothing is projected, and the film's backdrop behind it.
    @State private var cardImage: CGImage?
    @State private var backdrop: UIImage?
    /// The load that already started by itself, so a pause isn't undone.
    @State private var autoplayedLoad = -1
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Seconds of inactivity before the controls hide during playback.
    static let controlsHideDelay: Duration = .seconds(3.5)
    /// Horizontal field of view in landscape: wide enough that the room surrounds the screen.
    static let landscapeFieldOfView: Float = 90

    private var isLandscape: Bool { verticalSizeClass == .compact }

    /// What's loaded into the projector; a change reloads it.
    private struct ProjectionKey: Equatable {
        var video: VirtualCinemaFeature.State.ProjectedVideo?
        var attempt: Int
    }

    private struct CardKey: Equatable {
        var content: CinemaScreenCard.Content?
        var hasBackdrop: Bool
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let seat = store.viewingSeat {
                auditorium(seat: seat)
                    .transition(.opacity)
            } else {
                CinemaSeatChooser(store: store, mode: .entering)
                    .transition(.opacity)
            }
        }
        .animation(FrameMotion.smooth, value: store.isSeated)
        .preferredColorScheme(.dark)
        .statusBarHidden(store.isSeated)
        // Find the film's trailers while the viewer picks a seat.
        .task { store.send(.task) }
        .task(id: ProjectionKey(video: store.projectedVideo, attempt: store.loadAttempt)) {
            if let video = store.projectedVideo {
                await projector.load(CinemaSource(origin: .authorizedURL(video.url), title: video.title, credit: video.credit))
                beginShowIfReady()
            } else {
                projector.release()
            }
        }
        .task(id: store.resolution?.backdropURL) {
            backdrop = await Self.image(at: store.resolution?.backdropURL)
        }
        .task(id: CardKey(content: cardContent, hasBackdrop: backdrop != nil)) {
            cardImage = cardContent.flatMap { CinemaScreenCard.render($0, backdrop: backdrop) }
        }
        // A little louder near the front, a little quieter at the back.
        .onChange(of: store.seat, initial: true) { _, seat in
            if let seat, let viewing = store.state.viewing(from: seat) {
                projector.setSeat(distanceToScreen: viewing.distanceToScreenCenter)
            }
            beginShowIfReady()
        }
        .onChange(of: projector.state) { _, state in
            if case .failed = state, let issue = projector.failureIssue {
                store.send(.projectionFailed(issue))
            }
            beginShowIfReady()
        }
        .onDisappear { projector.release() }
        .allowsLandscape()
        .sheet(isPresented: Binding(
            get: { store.isChangingSeat },
            set: { if !$0 { store.send(.changeSeatDismissed) } }
        )) {
            CinemaSeatChooser(store: store, mode: .changing)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(FrameColor.canvas)
        }
    }

    /// The card's content, when the screen shows a card rather than a trailer.
    private var cardContent: CinemaScreenCard.Content? {
        guard !store.isProjecting else { return nil }
        let film = store.film.name
        if let issue = store.unavailableIssue {
            return .init(kind: .unavailable(issue), film: film, watchVerified: store.watchLink?.isVerified ?? false)
        }
        return store.screen == .finding ? .init(kind: .finding, film: film, watchVerified: false) : nil
    }

    // MARK: Auditorium

    private func auditorium(seat: Seat) -> some View {
        ZStack {
            SeatViewport(
                map: store.map, room: store.room, seat: seat, highlighted: [],
                // A wider lens in landscape, so the walls and nearby seats stay in view around the
                // screen (the perspective is still exact for the seat; it's like a wider-angle eye).
                fieldOfView: isLandscape ? Self.landscapeFieldOfView : 70,
                cinema: store.isProjecting ? projector : nil,
                resetCount: store.cameraResetCount, showsRecenterButton: false,
                // The projector runs its own show; a card on the screen dims the house a little.
                show: store.isProjecting ? nil : store.unavailableIssue != nil,
                screenCard: store.isProjecting ? nil : cardImage,
                onScreenRectChange: { screenRect = $0 }
            )
            // RealityView keeps drawing for the orientation it was built in, so the room would
            // appear turned on its side after a rotation. Rebuild it instead: the trailer keeps
            // playing (its player lives outside the view), and the lights stay as they were. The
            // swap is immediate: fading would keep the old room beside the new one, and the picture
            // could stay frozen until the next touch.
            .id(isLandscape)
            .transition(.identity)
            .ignoresSafeArea()
            .onTapGesture {
                controlsVisible.toggle()
                if controlsVisible { interaction += 1 }
            }

            if let issue = store.unavailableIssue {
                cardTargets(issue)
            }

            if controlsVisible || voiceOverEnabled {
                CinemaControls(
                    store: store, projector: store.isProjecting ? projector : nil, seat: seat, isLandscape: isLandscape
                ) { interaction += 1 }
                    .transition(.opacity)
            } else {
                // Even with the controls tucked away, it's clear what this is.
                VStack {
                    Text("VIRTUAL CINEMA")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2.5)
                        .foregroundStyle(Color.white.opacity(0.35))
                        .padding(.top, FrameSpacing.xs)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: controlsVisible)
        .task(id: interaction) {
            try? await Task.sleep(for: Self.controlsHideDelay)
            guard !Task.isCancelled, projector.isPlaying, store.isProjecting, !store.isChangingSeat, !voiceOverEnabled else { return }
            controlsVisible = false
        }
        .onChange(of: projector.isPlaying) { _, playing in
            if playing { interaction += 1 } else { controlsVisible = true }
        }
        .onChange(of: store.unavailableIssue) { _, issue in
            if issue != nil { controlsVisible = true }
        }
    }

    /// Tap targets over the card's buttons, wherever the screen appears from this seat (at least
    /// 44 points, so they work from the back row too). The same actions are in the controls below.
    private func cardTargets(_ issue: CinemaTrailerIssue) -> some View {
        GeometryReader { proxy in
            if let rect = screenRect, rect.intersects(CGRect(origin: .zero, size: proxy.size)) {
                ForEach(CinemaScreenCard.Target.allCases) { target in
                    let frame = target.frame(in: rect)
                    Button {
                        interaction += 1
                        perform(target, issue: issue)
                    } label: {
                        Color.clear.contentShape(Capsule())
                    }
                    .frame(width: max(44, frame.width), height: max(44, frame.height))
                    .position(x: frame.midX, y: frame.midY)
                    .accessibilityLabel(target.label(for: issue, watchVerified: store.watchLink?.isVerified ?? false))
                }
            }
        }
        .ignoresSafeArea()
    }

    private func perform(_ target: CinemaScreenCard.Target, issue: CinemaTrailerIssue) {
        switch target {
        case .primary: store.send(issue.offersRetry ? .retryTapped : .watchOnYouTubeTapped)
        case .returnToMovie: store.send(.returnToMovieTapped)
        }
    }

    /// Once seated with a trailer loaded: the house lights go down, then it starts by itself.
    private func beginShowIfReady() {
        guard store.isProjecting, store.isSeated, projector.state == .ready, autoplayedLoad != projector.loadID else { return }
        autoplayedLoad = projector.loadID
        projector.beginShow()
        let load = projector.loadID
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Double(CinemaLighting.dimDuration)))
            guard projector.loadID == load, projector.state == .ready else { return }
            projector.play()
        }
    }

    private static func image(at url: URL?) async -> UIImage? {
        guard let url, let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

// MARK: - Controls

/// The cinema's floating controls: exit, title and change seat at the top; below, the trailer's
/// playback controls, or what the screen's card offers when nothing is projected.
private struct CinemaControls: View {
    @Bindable var store: StoreOf<VirtualCinemaFeature>
    /// Set while a video is projected onto the 3D screen.
    let projector: CinemaPlaybackService?
    let seat: Seat
    let isLandscape: Bool
    let onInteraction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if !isLandscape {
                VirtualCinemaLabel()
                    .padding(.top, FrameSpacing.xs)
            }
            Spacer(minLength: 0)
            Group {
                if let projector {
                    if isLandscape { landscapeProjectorBar(projector) } else { projectorPanel(projector) }
                } else if let issue = store.unavailableIssue {
                    unavailablePanel(issue)
                } else {
                    findingPanel
                }
            }
            .frame(maxWidth: isLandscape ? 720 : 560)
            .padding(.horizontal, FrameSpacing.sm)
            .padding(.bottom, FrameSpacing.xs)
        }
    }

    private var stateName: String {
        if projector != nil { return "Projected in 3D" }
        if store.unavailableIssue != nil { return "Trailer unavailable" }
        return "Finding the trailer"
    }

    private var topBar: some View {
        HStack(spacing: FrameSpacing.sm) {
            roundButton("xmark", label: "Exit cinema") { store.send(.exitTapped) }
            Spacer(minLength: 0)
            VStack(spacing: 1) {
                Text(store.film.name)
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(1)
                Text("Row \(seat.row) · Seat \(seat.number) · \(stateName)")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            roundButton("chair.lounge.fill", label: "Change seat") {
                onInteraction()
                store.send(.changeSeatTapped)
            }
        }
        .padding(.horizontal, FrameSpacing.md)
        .padding(.top, FrameSpacing.sm)
    }

    // MARK: Projecting

    private func landscapeProjectorBar(_ projector: CinemaPlaybackService) -> some View {
        HStack(spacing: FrameSpacing.sm) {
            ProjectedBadge()
            compactButton(projector.isPlaying ? "pause.fill" : "play.fill", label: projector.isPlaying ? "Pause" : "Play") {
                projector.togglePlayback()
            }
            .disabled(!projector.hasVideo)
            ProjectorSeekBar(cinema: projector, onInteraction: onInteraction, compact: true)
            compactButton(projector.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: projector.isMuted ? "Unmute" : "Mute") {
                projector.setMuted(!projector.isMuted)
            }
            compactButton("arrow.counterclockwise", label: "Restart") { projector.restart() }
            compactButton("scope", label: "Reset camera") { store.send(.resetCameraTapped) }
            videoMenu
        }
        .padding(.horizontal, FrameSpacing.md)
        .padding(.vertical, 6)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.72)
    }

    private func projectorPanel(_ projector: CinemaPlaybackService) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            VStack(alignment: .leading, spacing: 4) {
                ProjectedBadge()
                Text(store.projectedVideo?.title ?? "Trailer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(1)
                Text(status(projector))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FrameColor.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ProjectorSeekBar(cinema: projector, onInteraction: onInteraction)
            HStack(spacing: 0) {
                compactButton("arrow.counterclockwise", label: "Restart") { projector.restart() }
                compactButton(projector.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: projector.isMuted ? "Unmute" : "Mute") {
                    projector.setMuted(!projector.isMuted)
                }
                playButton(projector)
                compactButton("scope", label: "Reset camera") { store.send(.resetCameraTapped) }
                videoMenu
            }
        }
        .padding(FrameSpacing.md)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.72)
    }

    private func status(_ projector: CinemaPlaybackService) -> String {
        switch projector.state {
        case .loading: return "Loading the trailer…"
        case let .failed(message): return message
        case .ended: return "Finished · press play to watch again"
        case .ready: return projector.isShowing ? "The lights are going down…" : "Ready"
        default: return store.projectedVideo?.credit ?? ""
        }
    }

    private func playButton(_ projector: CinemaPlaybackService) -> some View {
        Button {
            onInteraction()
            projector.togglePlayback()
        } label: {
            ZStack {
                Circle().fill(FrameColor.ivory)
                if projector.state == .loading || projector.state == .buffering {
                    ProgressView().tint(FrameColor.ink)
                } else {
                    Image(systemName: projector.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(FrameColor.ink)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 56, height: 56)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressable)
        .disabled(!projector.hasVideo)
        .accessibilityLabel(projector.isPlaying ? "Pause" : "Play")
    }

    // MARK: Unavailable and finding

    private func unavailablePanel(_ issue: CinemaTrailerIssue) -> some View {
        let verified = store.watchLink?.isVerified ?? false
        let message = VStack(alignment: .leading, spacing: 3) {
            Text(issue.headline)
                .font(.system(size: 11, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(FrameColor.rose)
            Text(issue.message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(FrameColor.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        let primary = pillButton(CinemaScreenCard.Target.primary.label(for: issue, watchVerified: verified), primary: true) {
            store.send(issue.offersRetry ? .retryTapped : .watchOnYouTubeTapped)
        }
        let back = pillButton("Return to Movie", primary: false) { store.send(.returnToMovieTapped) }
        let camera = compactButton("scope", label: "Reset camera") { store.send(.resetCameraTapped) }
        return Group {
            if isLandscape {
                HStack(spacing: FrameSpacing.sm) {
                    message.frame(maxWidth: .infinity, alignment: .leading)
                    primary
                    back
                    camera
                    videoMenu
                }
            } else {
                // Portrait: the icons sit beside the message so both buttons get the full row.
                VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                    HStack(alignment: .top, spacing: FrameSpacing.xs) {
                        message.frame(maxWidth: .infinity, alignment: .leading)
                        camera
                        videoMenu
                    }
                    HStack(spacing: FrameSpacing.xs) {
                        primary.frame(maxWidth: .infinity)
                        back.frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(FrameSpacing.md)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.72)
    }

    private var findingPanel: some View {
        HStack(spacing: FrameSpacing.sm) {
            ProgressView().tint(FrameColor.textSecondary)
            Text("Finding a trailer that can play on this screen…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(FrameColor.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(FrameSpacing.md)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.72)
    }

    // MARK: Menu and buttons

    /// The film's projectable trailers, when there's more than one.
    @ViewBuilder
    private var videoMenu: some View {
        let trailers = store.directTrailers
        if trailers.count > 1 {
            Menu {
                Section("Trailers for \(store.film.name)") {
                    ForEach(Array(trailers.enumerated()), id: \.element.id) { index, trailer in
                        Button {
                            onInteraction()
                            store.send(.directTrailerPicked(index))
                        } label: {
                            if store.projectedVideo?.url == trailer.url {
                                Label(trailer.title, systemImage: "checkmark")
                            } else {
                                Text(trailer.title)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "film.stack")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FrameColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .tapMargin(2)
            }
            .simultaneousGesture(TapGesture().onEnded(onInteraction))
            .accessibilityLabel("Videos")
        }
    }

    private func pillButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            onInteraction()
            action()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(primary ? FrameColor.ink : FrameColor.textPrimary)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Capsule().fill(primary ? AnyShapeStyle(FrameColor.ivory) : AnyShapeStyle(Color.white.opacity(0.1))))
                .fixedSize(horizontal: isLandscape, vertical: false)
        }
        .buttonStyle(.pressable)
    }

    private func compactButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            onInteraction()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(FrameColor.textPrimary)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 40, maxWidth: isLandscape || store.unavailableIssue != nil ? 40 : .infinity, minHeight: 40)
                .tapMargin(2)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
                .glassSurface(in: Circle(), tintOpacity: 0.45)
        }
        .buttonStyle(.pressable)
        .foregroundStyle(FrameColor.textPrimary)
        .accessibilityLabel(label)
    }
}

/// Marks a trailer that's really on the 3D screen.
private struct ProjectedBadge: View {
    var body: some View {
        Label("PROJECTED IN 3D", systemImage: "cube.transparent")
            .font(.system(size: 10, weight: .bold))
            .tracking(1)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(FrameColor.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(FrameColor.rose))
            .accessibilityLabel("Projected in 3D on the cinema screen")
    }
}

/// The persistent "this isn't a real theater" label.
private struct VirtualCinemaLabel: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 11, weight: .bold))
            Text("Virtual cinema · a typical auditorium, not a specific theater")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(FrameColor.rose)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(FrameColor.crimson.opacity(0.5), lineWidth: 0.5))
        .padding(.horizontal, FrameSpacing.lg)
        .accessibilityElement(children: .combine)
    }
}

/// A thin seek bar with elapsed and remaining time for a projected video. Drag to scrub.
private struct ProjectorSeekBar: View {
    let cinema: CinemaPlaybackService
    let onInteraction: () -> Void
    /// One line: elapsed time, the bar, remaining time.
    var compact = false
    @State private var scrubTime: Double?

    private var shownTime: Double { scrubTime ?? cinema.currentTime }
    private var progress: Double { cinema.duration > 0 ? min(1, max(0, shownTime / cinema.duration)) : 0 }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: FrameSpacing.xs) {
                    Text(CinemaPlaybackService.timeText(shownTime))
                    bar
                    Text("-\(CinemaPlaybackService.timeText(max(0, cinema.duration - shownTime)))")
                }
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(FrameColor.textSecondary)
            } else {
                VStack(spacing: 4) {
                    bar
                    HStack {
                        Text(CinemaPlaybackService.timeText(shownTime))
                        Spacer()
                        Text("-\(CinemaPlaybackService.timeText(max(0, cinema.duration - shownTime)))")
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(FrameColor.textSecondary)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(CinemaPlaybackService.timeText(shownTime)) of \(CinemaPlaybackService.timeText(cinema.duration))")
        .accessibilityAdjustableAction { direction in
            onInteraction()
            switch direction {
            case .increment: cinema.seek(to: cinema.currentTime + 10)
            case .decrement: cinema.seek(to: cinema.currentTime - 10)
            @unknown default: break
            }
        }
    }

    private var bar: some View {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16)).frame(height: scrubTime == nil ? 4 : 6)
                    Capsule().fill(FrameColor.ivory).frame(width: proxy.size.width * progress, height: scrubTime == nil ? 4 : 6)
                    Circle()
                        .fill(FrameColor.ivory)
                        .frame(width: scrubTime == nil ? 12 : 18, height: scrubTime == nil ? 12 : 18)
                        .offset(x: proxy.size.width * progress - (scrubTime == nil ? 6 : 9))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard cinema.duration > 0, proxy.size.width > 0 else { return }
                            onInteraction()
                            scrubTime = min(1, max(0, value.location.x / proxy.size.width)) * cinema.duration
                        }
                        .onEnded { _ in
                            if let scrubTime { cinema.seek(to: scrubTime) }
                            scrubTime = nil
                        }
                )
            }
            .frame(height: 22)
    }
}

// MARK: - Seat chart

/// The virtual cinema's seat chart: on entering, full screen; while watching, a sheet over the
/// auditorium (the trailer keeps playing behind it).
struct CinemaSeatChooser: View {
    enum Mode {
        case entering
        case changing
    }

    @Bindable var store: StoreOf<VirtualCinemaFeature>
    let mode: Mode

    var body: some View {
        ZStack {
            if mode == .entering {
                CinematicBackground()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                    header
                    SeatMapCanvas(map: store.map, selection: [store.pendingSeat]) { id in
                        store.send(.seatPicked(id), animation: FrameMotion.snappy)
                    }
                    HStack(spacing: FrameSpacing.xs) {
                        ForEach(store.quickPicks) { pick in
                            SelectableChip(text: pick.name, isSelected: store.pendingSeat == pick.seat) {
                                store.send(.seatPicked(pick.seat), animation: FrameMotion.snappy)
                            }
                        }
                    }
                    if let seat = store.pendingSeatDetails, let viewing = store.state.viewing(from: seat.id) {
                        seatSummary(seat, viewing)
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.top, mode == .entering ? FrameSpacing.md : FrameSpacing.lg)
                .padding(.bottom, FrameSpacing.xl)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { actionBar }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var header: some View {
        switch mode {
        case .entering:
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                Button { store.send(.exitTapped) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 40, height: 40)
                        .glassSurface(in: Circle(), tintOpacity: 0.35)
                        .tapMargin(4)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(FrameColor.textPrimary)
                .accessibilityLabel("Close")

                Text("Virtual cinema")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text("Choose your seat")
                    .frameFont(.title1)
                    .foregroundStyle(FrameColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(store.film.name) · a typical auditorium, not a real theater. You can change seats at any time.")
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .changing:
            VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                Text("Change seat")
                    .frameFont(.title2)
                    .foregroundStyle(FrameColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("The trailer keeps playing while you choose.")
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
            }
        }
    }

    private func seatSummary(_ seat: Seat, _ viewing: ViewingGeometry) -> some View {
        HStack(spacing: FrameSpacing.md) {
            Image(systemName: "chair.lounge.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .frame(width: 40, height: 40)
                .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Row \(seat.row) · Seat \(seat.number)")
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                Text("\(viewing.distanceText) from the screen · fills \(viewing.horizontalAngleText) of your view · \(viewing.offCenterText.lowercased())")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(FrameSpacing.md - 2)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        .accessibilityElement(children: .combine)
    }

    private var actionBar: some View {
        HStack(spacing: FrameSpacing.sm) {
            if mode == .changing {
                Button { store.send(.changeSeatDismissed) } label: {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
            }
            Button { store.send(.sitTapped, animation: FrameMotion.smooth) } label: {
                Label(mode == .entering ? "Enter Cinema" : "Sit Here", systemImage: mode == .entering ? "play.fill" : "chair.lounge.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.framePrimary)
        }
        .padding(.horizontal, FrameSpacing.screenMargin)
        .padding(.vertical, FrameSpacing.sm)
        .background(
            LinearGradient(colors: [FrameColor.canvas.opacity(0), FrameColor.canvas], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }
}
