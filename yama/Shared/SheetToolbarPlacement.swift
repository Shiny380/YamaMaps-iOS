import SwiftUI

func sheetMainActionToolbarPlacement(for actionDockSide: MapActionDockSide) -> ToolbarItemPlacement {
    switch actionDockSide {
    case .bottomLeft:
        .topBarLeading
    case .bottomRight:
        .topBarTrailing
    }
}

func sheetAlternateActionToolbarPlacement(for actionDockSide: MapActionDockSide) -> ToolbarItemPlacement {
    switch actionDockSide {
    case .bottomLeft:
        .topBarTrailing
    case .bottomRight:
        .topBarLeading
    }
}
