import Foundation

enum DragOrigin { case none, grid, panel }

enum DragZone { case left, center, right }

struct CellHit {
    let cellId: UUID
    let index: Int
    let zone: DragZone
}