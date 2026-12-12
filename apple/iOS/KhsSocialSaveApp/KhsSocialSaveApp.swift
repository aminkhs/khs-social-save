import SwiftUI
import KhsSocialSaveCore

enum AppDestination: Hashable {
    case collection(id: String?, startInTimeline: Bool)
    case mediaDetail(itemId: String)
}

@main
struct KhsSocialSaveApp: App {
    @StateObject private var repository = KhsRepository()
    @StateObject private var toast = ToastCenter()

    var body: some Scene {
        WindowGroup {
            RootContainerView(repository: repository, toast: toast)
                .preferredColorScheme(preferredScheme(repository.prefs.themeMode))
        }
    }

    private func preferredScheme(_ mode: ThemeMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

private struct RootContainerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var repository: KhsRepository
    @ObservedObject var toast: ToastCenter

    @State private var selectedTab: MainTab = .collections
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                Group {
                    switch selectedTab {
                    case .collections:
                        HomeCollectionsScreen(
                            repository: repository,
                            toast: toast,
                            onOpenCollection: { colId in
                                path.append(AppDestination.collection(id: colId, startInTimeline: false))
                            },
                            onOpenAllSaves: { startTimeline in
                                path.append(AppDestination.collection(id: nil, startInTimeline: startTimeline))
                            },
                            onOpenOffline: {
                                selectedTab = .offline
                            },
                            onOpenItem: { itemId in
                                path.append(AppDestination.mediaDetail(itemId: itemId))
                            }
                        )

                    case .offline:
                        OfflineFilesScreen(
                            repository: repository,
                            toast: toast,
                            onOpenItem: { itemId in
                                path.append(AppDestination.mediaDetail(itemId: itemId))
                            }
                        )

                    case .settings:
                        SettingsScreen(repository: repository, toast: toast)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.layoutDirection, .rightToLeft)

                // Floating KHS Capsule Bottom Bar (hidden automatically when pushed to detail screens)
                if path.isEmpty {
                    KhsBottomNavBar(
                        selectedTab: $selectedTab,
                        offlineBadgeCount: repository.offlineReadyCount
                    )
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
            .navigationDestination(for: AppDestination.self) { dest in
                switch dest {
                case .collection(let id, let startTimeline):
                    CollectionDetailScreen(
                        repository: repository,
                        toast: toast,
                        collectionId: id,
                        startInTimeline: startTimeline,
                        onOpenItem: { itemId in
                            path.append(AppDestination.mediaDetail(itemId: itemId))
                        }
                    )
                    .environment(\.layoutDirection, .rightToLeft)

                case .mediaDetail(let itemId):
                    MediaDetailScreen(
                        repository: repository,
                        toast: toast,
                        itemId: itemId
                    )
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .environment(\.layoutDirection, .leftToRight)
        .overlay(alignment: .top) {
            ToastOverlay(message: toast.message)
                .environment(\.layoutDirection, .rightToLeft)
                .padding(.top, 12)
        }
        .task {
            await repository.reloadFromDisk(pickUpPendingDownloads: true)
            if repository.prefs.isLoggedIn {
                repository.scheduleBackgroundSync()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    // Picks up anything newly saved by the iOS Share Extension & starts queued offline downloads!
                    await repository.reloadFromDisk(pickUpPendingDownloads: true)
                }
            }
        }
        .onOpenURL { url in
            // Support deep link `khssave://pickup` triggered optionally by Share Extension
            if url.scheme == "khssave" {
                Task {
                    await repository.reloadFromDisk(pickUpPendingDownloads: true)
                }
            }
        }
    }
}
