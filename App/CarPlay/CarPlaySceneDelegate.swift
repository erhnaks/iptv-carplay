#if HARBOR_CARPLAY
import CarPlay
import Combine
import CoreMedia
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
    private let model = AppModel.shared
    private weak var controller: CPInterfaceController?
    private var configuration: CPSessionConfiguration?
    private var observation: AnyCancellable?
    private var root: CPListTemplate?
    private var page = 0
    private var channelTask: Task<Void, Never>?
    private var channelList: CPListTemplate?
    private var playingRows: [(CPListItem, String)] = []
    private enum Preparation: String { case automatic, native, repackage, audioOnly, convert }
    private var preparation = Preparation(rawValue: UserDefaults.standard.string(forKey: "HarborCarPlayPreparation") ?? "automatic") ?? .automatic
    private var reportedFailure = false

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        playbackTrace("CarPlay scene connected")
        controller = interfaceController
        let config = CPSessionConfiguration(delegate: self)
        configuration = config
        model.playback.carConnected = true
        model.playback.carSupportsVideo = config.supportsVideoPlayback
        root = CPListTemplate(title: "Harbor", sections: [])
        if let root {
            interfaceController.setRootTemplate(root, animated: false) { [weak self] success, _ in
                if !success { self?.model.playback.carSupportsVideo = false }
            }
        }
        observation = model.$libraryRevision.combineLatest(model.$loading).sink { [weak self] _, _ in
            Task { @MainActor in
                self?.page = 0
                self?.rebuild()
            }
        }
        model.playback.onChange = { [weak self] in
            self?.updatePlayingRows()
            self?.reportFailure()
        }
        model.start()
        Task { await SubscriptionStore.shared.refreshAccess() }
        rebuild()
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        playbackTrace("CarPlay scene disconnected")
        observation = nil
        channelTask?.cancel(); channelTask = nil
        model.playback.onChange = nil
        if model.playback.destination == .car { model.playback.stop(reason: "carDisconnected") }
        model.playback.carConnected = false
        model.playback.carSupportsVideo = false
        configuration = nil
        controller = nil
        root = nil
        channelList = nil
        playingRows.removeAll()
    }

    func sessionConfiguration(_ sessionConfiguration: CPSessionConfiguration,
                              limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface) {
        // The vehicle/system controls actual video availability. Never override its policy.
        rebuild()
    }

    private func rebuild() {
        guard let root, controller != nil else { return }
        playingRows.removeAll()
        guard configuration?.supportsVideoPlayback == true else {
            channelTask?.cancel()
            root.emptyViewTitleVariants = [String(localized: "Video isn't supported in this session.")]
            root.showsSpinnerWhileEmpty = false
            root.updateSections([])
            channelList?.updateSections([])
            return
        }
        let native = playable(String(localized: "Play native HLS sample"),
                              detail: String(localized: "Routing control · Apple HTTPS HLS"),
                              url: DiagnosticSample.url, engine: .native)
        let vlc = playable(String(localized: "VLC receiver probe · unproven"),
                           detail: String(localized: "Physical picture and sound verification required"),
                           url: DiagnosticSample.url, engine: .vlc)
        let browse = CPListItem(text: model.selectedKind.title, detailText: preparationTitle)
        browse.accessoryType = .disclosureIndicator
        browse.handler = { [weak self] _, completion in
            defer { completion() }
            self?.openChannels()
        }
        let mode = CPListItem(text: String(localized: "Playback mode"), detailText: preparationTitle)
        mode.accessoryType = .disclosureIndicator
        mode.handler = { [weak self] _, done in self?.choosePreparation(); done() }
        root.updateSections([CPListSection(items: [native, browse, mode, vlc])])
        rebuildChannels()
    }

    private func openChannels() {
        guard let controller else { return }
        let list = CPListTemplate(title: model.selectedKind.title, sections: [])
        channelList = list
        page = 0
        rebuildChannels()
        controller.pushTemplate(list, animated: true, completion: nil)
    }

    private func rebuildChannels() {
        guard let list = channelList else { return }
        let limit = max(1, min(40, CPListTemplate.maximumItemCount - 2))
        channelTask?.cancel()
        guard let source = model.source else {
            list.showsSpinnerWhileEmpty = model.loading
            list.emptyViewTitleVariants = [String(localized: model.loading ? "Loading playlist…" : "Add or reload a playlist on your iPhone.")]
            list.updateSections([])
            return
        }
        let selectedPage = page
        let revision = model.libraryRevision
        channelTask = Task { [weak self, weak list] in
            guard let self, let list else { return }
            do {
                let result = try await model.page(source, offset: selectedPage * limit, limit: limit)
                guard !Task.isCancelled, selectedPage == page, revision == model.libraryRevision,
                      channelList === list, controller != nil, configuration?.supportsVideoPlayback == true else { return }
                // Discard old paginated rows while preserving the root probes.
                playingRows = Array(playingRows.prefix(2))
                var rows = result.channels.compactMap { channel -> CPListItem? in
                    guard let url = channel.url else { return nil }
                    let engine: PlaybackCoordinator.Engine = self.preparation == .native ? .native : .compatibility
                    return self.playable(channel.displayTitle, detail: channel.group,
                        url: self.preparation == .native ? (channel.carPlayURL ?? url) : url, engine: engine,
                        preferredNativeURL: channel.carPlayURL)
                }
                if selectedPage > 0 { rows.insert(pageItem("Previous channels", delta: -1), at: 0) }
                if result.nextOffset != nil { rows.append(pageItem("More channels", delta: 1)) }
                list.showsSpinnerWhileEmpty = model.loading
                list.emptyViewTitleVariants = [String(localized: "Add or reload a playlist on your iPhone.")]
                list.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows)])
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                list.showsSpinnerWhileEmpty = false
                list.emptyViewTitleVariants = [String(localized: "Add or reload a playlist on your iPhone.")]
            }
        }
    }

    private func pageItem(_ key: String.LocalizationValue, delta: Int) -> CPListItem {
        let item = CPListItem(text: String(localized: key), detailText: nil)
        item.handler = { [weak self] _, completion in
            defer { completion() }
            guard let self else { return }
            self.page = max(0, self.page + delta)
            self.rebuildChannels()
        }
        return item
    }

    private func playable(_ title: String, detail: String?, url: URL, engine: PlaybackCoordinator.Engine,
                          preferredNativeURL: URL? = nil) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail)
        item.playbackConfiguration = CPPlaybackConfiguration(preferredPresentation: .video, playbackAction: .play,
                                                             elapsedTime: .zero, duration: .zero)
        item.handler = { [weak self] _, completion in
            defer { completion() }
            guard let self, self.configuration?.supportsVideoPlayback == true else { return }
            guard SubscriptionStore.shared.canPlay else {
                let alert = CPAlertTemplate(titleVariants: [subscriptionText("EAZY Pro is required for playback. Open the iPhone app when safely parked to subscribe or restore purchases.")], actions: [
                    CPAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in
                        self?.controller?.dismissTemplate(animated: true, completion: nil)
                    }
                ])
                self.controller?.presentTemplate(alert, animated: true, completion: nil)
                Task { await SubscriptionStore.shared.refreshAccess() }
                return
            }
            switch self.preparation {
            case .automatic: self.model.playback.compatibility.mode = .automatic
            case .audioOnly: self.model.playback.compatibility.mode = .audioOnly
            case .convert: self.model.playback.compatibility.mode = .convert
            case .native, .repackage: self.model.playback.compatibility.mode = .repackage
            }
            self.reportedFailure = false
            self.model.playback.play(url: url, title: title, using: engine, destination: .car,
                                     preferredNativeURL: preferredNativeURL)
        }
        playingRows.append((item, title))
        return item
    }

    private func updatePlayingRows() {
        for (item, title) in playingRows {
            item.isPlaying = model.playback.destination == .car && model.playback.title == title && model.playback.state == .playing
        }
    }

    private var preparationTitle: String {
        switch preparation {
        case .automatic: String(localized: "Auto · choose compatible playback")
        case .native: String(localized: "Native · prefer provider HLS")
        case .repackage: String(localized: "Repackage on iPhone")
        case .audioOnly: String(localized: "Convert audio only · preserve video")
        case .convert: String(localized: "Convert to H.264 on iPhone")
        }
    }

    private func choosePreparation() {
        let choices: [(Preparation, String)] = [(.automatic, String(localized: "Auto · choose compatible playback")),
            (.native, String(localized: "Native · prefer provider HLS")),
            (.repackage, String(localized: "Repackage on iPhone")),
            (.audioOnly, String(localized: "Convert audio only · preserve video")),
            (.convert, String(localized: "Convert to H.264 on iPhone"))]
        let rows = choices.map { choice, title in
            let item = CPListItem(text: title, detailText: nil)
            item.handler = { [weak self] _, done in
                defer { done() }
                guard let self else { return }
                self.preparation = choice
                UserDefaults.standard.set(choice.rawValue, forKey: "HarborCarPlayPreparation")
                self.rebuild()
                self.controller?.popTemplate(animated: true, completion: nil)
            }
            return item
        }
        controller?.pushTemplate(CPListTemplate(title: String(localized: "Playback mode"),
                                               sections: [CPListSection(items: rows)]), animated: true, completion: nil)
    }

    private func reportFailure() {
        guard model.playback.destination == .car, model.playback.state == .failed, !reportedFailure else { return }
        reportedFailure = true
        let alert = CPAlertTemplate(titleVariants: [model.playback.failureMessage], actions: [
            CPAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in
                self?.controller?.dismissTemplate(animated: true, completion: nil)
            }
        ])
        controller?.presentTemplate(alert, animated: true, completion: nil)
    }
}
#endif
