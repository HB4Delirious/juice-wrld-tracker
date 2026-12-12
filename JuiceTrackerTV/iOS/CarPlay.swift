import CarPlay

/// Juice Tracker in the car: tabs for your Plex playlists, what you played last, and a shuffle of each era, then the
/// system's Now Playing screen (it reads TVPlayer's Now Playing info and remote commands, so nothing else is needed).
@MainActor final class CarPlayScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var car: CPInterfaceController?
    private var watching: Task<Void, Never>?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect controller: CPInterfaceController) {
        car = controller
        controller.setRootTemplate(tabs(), animated: false, completion: nil)
        // the library may still be loading when the car connects: rebuild the tabs when it changes
        watching = Task { [weak self] in
            for await _ in TVStore.shared.$trackFor.values.dropFirst() { self?.car?.setRootTemplate(self?.tabs() ?? CPTabBarTemplate(templates: []), animated: false, completion: nil) }
        }
        if TVStore.shared.catalog.isEmpty { Task { await TVStore.shared.load() } }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnect controller: CPInterfaceController) {
        watching?.cancel(); car = nil
    }

    private func tabs() -> CPTabBarTemplate {
        let store = TVStore.shared
        let playlists = store.playlists.map { p in item(p.title, "\(p.songs.count) songs", image: "jt-sticker4") { TVPlayer.shared.play(p.songs) } }
        let recent = Array(store.trackFor.filter { $0.value.lastPlayed > 0 }.sorted { $0.value.lastPlayed > $1.value.lastPlayed }.prefix(40).map(\.key))
        let recentItems = recent.enumerated().map { n, i in
            item(store.catalog[i].name, Engine.eraName(store.catalog[i]), image: eraSticker(store.catalog[i].era, fallback: i)) { TVPlayer.shared.play(recent, at: n) }
        }
        let eras = Engine.eraStats(store.catalog, owned: store.owned, eras: store.eras).filter { $0.have > 0 && $0.name != Engine.noEra }
        let eraItems = eras.enumerated().map { n, e in
            item(e.name, "\(e.have) songs", image: eraSticker(e.name, fallback: n)) {
                TVPlayer.shared.play(store.ownedSorted.filter { Engine.eraName(store.catalog[$0]) == e.name }.shuffled())
            }
        }
        let empty = Plex.signedIn ? "Loading your library…" : "Sign in to Plex in Juice Tracker on your iPhone."
        return CPTabBarTemplate(templates: [
            list("Playlists", "music.note.list", playlists.isEmpty ? [CPListItem(text: Plex.signedIn ? "No playlists on your Plex server" : empty, detailText: nil)] : playlists),
            list("Recent", "clock", recentItems.isEmpty ? [CPListItem(text: empty, detailText: nil)] : recentItems),
            list("Eras", "shuffle", eraItems.isEmpty ? [CPListItem(text: empty, detailText: nil)] : eraItems),
        ])
    }

    private func list(_ title: String, _ symbol: String, _ items: [CPListItem]) -> CPListTemplate {
        let t = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        t.tabTitle = title; t.tabImage = UIImage(systemName: symbol)
        return t
    }

    private func item(_ text: String, _ detail: String, image: String, play: @escaping @MainActor () -> Void) -> CPListItem {
        let i = CPListItem(text: text, detailText: detail, image: UIImage(named: image))
        i.handler = { [weak self] _, done in
            play()
            if !(self?.car?.topTemplate is CPNowPlayingTemplate) { self?.car?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil) }
            done()
        }
        return i
    }
}
