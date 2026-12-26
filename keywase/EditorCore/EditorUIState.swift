import Combine
import Foundation

enum EditorUIMode: String {
    case basicEditing = "BASIC_EDITING"
    case sketchMode = "SKETCH_MODE"
}

enum CreativeTool: String, CaseIterable, Identifiable {
    case select
    case pencil
    case brush
    case line
    case rectangle
    case ellipse
    case arrow
    case text
    case motionPath

    var id: Self { self }

    var title: String {
        switch self {
        case .select: "Select"
        case .pencil: "Pencil"
        case .brush: "Brush"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .arrow: "Arrow"
        case .text: "Text"
        case .motionPath: "Motion Path"
        }
    }

    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .pencil: "pencil.tip"
        case .brush: "paintbrush.pointed"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .arrow: "arrow.right"
        case .text: "textformat"
        case .motionPath: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }

    var elementKind: SketchElementKind? {
        switch self {
        case .pencil, .brush: .freehand
        case .line: .line
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .arrow: .arrow
        case .text: .text
        case .select, .motionPath: nil
        }
    }
}

enum CreativeEasing: String, CaseIterable, Identifiable {
    case linear
    case easeIn
    case easeOut
    case easeInOut

    var id: Self { self }

    var title: String {
        switch self {
        case .linear: "Linear"
        case .easeIn: "Ease In"
        case .easeOut: "Ease Out"
        case .easeInOut: "Ease In & Out"
        }
    }
}

/// Transient workspace state, separate from media, timeline edits and history.
/// EditorView owns one instance and shares it with its contextual UI.
@MainActor
final class EditorUIState: ObservableObject {
    @Published private(set) var mode: EditorUIMode = .basicEditing
    @Published private(set) var creativeTool: CreativeTool = .pencil
    @Published var brushSize: Double = 6
    @Published var brushOpacity: Double = 1
    @Published var easing: CreativeEasing = .easeInOut

    var isSketchMode: Bool { mode == .sketchMode }

    var workspaceTitle: String {
        creativeTool == .motionPath ? "Motion" : "Sketch"
    }

    func enterSketchMode(tool: CreativeTool = .pencil) {
        creativeTool = tool
        mode = .sketchMode
    }

    func returnToEditing() {
        mode = .basicEditing
    }
}
