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
    private var channelList: CPListTemplate?
    private var playingRows: [(CPListItem, String)] = []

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
        observation = model.$channels.combineLatest(model.$loading).sink { [weak self] _, _ in
            Task { @MainActor in
                self?.page = 0
                self?.rebuild()
            }
        }
        model.playback.onChange = { [weak self] in self?.updatePlayingRows() }
        model.start()
        rebuild()
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        playbackTrace("CarPlay scene disconnected")
        observation = nil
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
        let browse = CPListItem(text: String(localized: "Channels"), detailText: String(localized: "Native playback · format support varies"))
        browse.accessoryType = .disclosureIndicator
        browse.handler = { [weak self] _, completion in
            defer { completion() }
            self?.openChannels()
        }
        root.updateSections([CPListSection(items: [native, browse, vlc])])
        rebuildChannels()
    }

    private func openChannels() {
        guard let controller else { return }
        let list = CPListTemplate(title: String(localized: "Channels"), sections: [])
        channelList = list
        page = 0
        rebuildChannels()
        controller.pushTemplate(list, animated: true, completion: nil)
    }

    private func rebuildChannels() {
        guard let list = channelList else { return }
        let limit = max(1, min(40, CPListTemplate.maximumItemCount - 2))
        let start = min(page * limit, model.channels.count)
        let end = min(start + limit, model.channels.count)
        // Discard old paginated rows while preserving the root probes.
        playingRows = Array(playingRows.prefix(2))
        var rows = model.channels[start..<end].compactMap { channel -> CPListItem? in
            guard let url = channel.url else { return nil }
            return playable(channel.name, detail: channel.group, url: url, engine: .native)
        }
        if page > 0 { rows.insert(pageItem("Previous channels", delta: -1), at: 0) }
        if end < model.channels.count { rows.append(pageItem("More channels", delta: 1)) }
        list.showsSpinnerWhileEmpty = model.loading
        list.emptyViewTitleVariants = [String(localized: model.loading ? "Loading playlist…" : "Add or reload a playlist on your iPhone.")]
        list.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows)])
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

    private func playable(_ title: String, detail: String?, url: URL, engine: PlaybackCoordinator.Engine) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail)
        item.playbackConfiguration = CPPlaybackConfiguration(preferredPresentation: .video, playbackAction: .play,
                                                             elapsedTime: .zero, duration: .zero)
        item.handler = { [weak self] _, completion in
            defer { completion() }
            guard let self, self.configuration?.supportsVideoPlayback == true else { return }
            self.model.playback.play(url: url, title: title, using: engine, destination: .car)
        }
        playingRows.append((item, title))
        return item
    }

    private func updatePlayingRows() {
        for (item, title) in playingRows {
            item.isPlaying = model.playback.destination == .car && model.playback.title == title && model.playback.state == .playing
        }
    }
}
#endif
