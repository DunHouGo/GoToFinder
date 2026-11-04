import Foundation

public enum FavoriteManagementAction: Hashable, Sendable {
    case importFinderSidebar
    case clearFavorites
}

public enum FavoriteManagementActions {
    public static func available(favoriteCount: Int) -> Set<FavoriteManagementAction> {
        var actions: Set<FavoriteManagementAction> = [.importFinderSidebar]
        if favoriteCount > 0 { actions.insert(.clearFavorites) }
        return actions
    }
}
