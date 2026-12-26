import CoreGraphics
import Foundation
import Testing
@testable import keywase

struct SketchDocumentTests {
    @Test @MainActor
    func legacyStrokeMigratesWithoutChangingItsGeometryOrTiming() {
        let legacy = SketchStroke(
            points: [SketchPoint(x: 0.1, y: 0.2), SketchPoint(x: 0.8, y: 0.7)],
            color: SketchColor(red: 1, green: 0.2, blue: 0.3),
            thickness: 24,
            opacity: 0.7,
            startTime: 2,
            duration: 4
        )

        let controller = SketchController(legacyStroke: legacy, framesPerSecond: 25)
        let migrated = controller.document.elements.first

        #expect(controller.document.elements.count == 1)
        #expect(migrated?.kind == .freehand)
        #expect(migrated?.points == legacy.points)
        #expect(migrated?.style.strokeColor == legacy.color)
        #expect(migrated?.style.thickness == 24)
        #expect(migrated?.startTime == 2)
        #expect(migrated?.duration == 4)
    }

    @Test @MainActor
    func createsAllVectorPrimitivesAndSupportsHistory() {
        let controller = SketchController(framesPerSecond: 25)
        let tools: [CreativeTool] = [.pencil, .brush, .line, .rectangle, .ellipse, .arrow]

        for (index, tool) in tools.enumerated() {
            let offset = Double(index) * 0.02
            controller.beginElement(
                tool: tool,
                at: SketchPoint(x: 0.1 + offset, y: 0.1),
                time: 1,
                timelineDuration: 30
            )
            controller.updateDraft(to: SketchPoint(x: 0.55 + offset, y: 0.6))
            controller.finishElement()
        }

        #expect(controller.document.elements.map(\.kind) == [
            .freehand, .freehand, .line, .rectangle, .ellipse, .arrow,
        ])
        #expect(controller.canUndo)

        controller.undo()
        #expect(controller.document.elements.count == 5)
        #expect(controller.canRedo)

        controller.redo()
        #expect(controller.document.elements.count == 6)
        #expect(controller.document.elements.last?.kind == .arrow)
    }

    @Test @MainActor
    func selectedElementCanMoveResizeStyleDuplicateAndDelete() throws {
        let element = SketchElement(
            kind: .rectangle,
            points: [SketchPoint(x: 0.1, y: 0.1), SketchPoint(x: 0.3, y: 0.3)],
            startTime: 0,
            duration: 10
        )
        let controller = SketchController(document: SketchDocument(elements: [element]))
        controller.select(element.id)

        controller.beginMoveSelected(at: SketchPoint(x: 0.2, y: 0.2))
        controller.updateTransform(to: SketchPoint(x: 0.4, y: 0.45))
        controller.finishTransform()
        #expect(abs((controller.selectedElement?.bounds.minX ?? 0) - 0.3) < 0.000_001)
        #expect(abs((controller.selectedElement?.bounds.minY ?? 0) - 0.35) < 0.000_001)

        controller.beginResizeSelected(handle: .bottomRight)
        controller.updateTransform(to: SketchPoint(x: 0.8, y: 0.85))
        controller.finishTransform()
        #expect(controller.selectedElement?.bounds.maxX == 0.8)
        #expect(controller.selectedElement?.bounds.maxY == 0.85)

        controller.setFillEnabled(true)
        controller.setThickness(42)
        controller.setOpacity(0.5)
        #expect(controller.selectedElement?.style.isFillEnabled == true)
        #expect(controller.selectedElement?.style.thickness == 42)
        #expect(controller.selectedElement?.style.opacity == 0.5)

        controller.duplicateSelected()
        #expect(controller.document.elements.count == 2)
        #expect(controller.selectedElement?.name.contains("Copy") == true)
        controller.moveSelectedBackward()
        #expect(controller.document.elements.first?.id == controller.selectedElementID)
        controller.deleteSelected()
        #expect(controller.document.elements.count == 1)

        let encoded = try JSONEncoder().encode(controller.document)
        let decoded = try JSONDecoder().decode(SketchDocument.self, from: encoded)
        #expect(decoded == controller.document)
    }

    @Test @MainActor
    func hitTestingUsesVisibleTopmostElementOnly() {
        let hiddenAtTime = SketchElement(
            kind: .rectangle,
            points: [SketchPoint(x: 0.1, y: 0.1), SketchPoint(x: 0.8, y: 0.8)],
            startTime: 20,
            duration: 5
        )
        let visible = SketchElement(
            kind: .line,
            points: [SketchPoint(x: 0.1, y: 0.1), SketchPoint(x: 0.8, y: 0.8)],
            startTime: 0,
            duration: 5
        )
        let controller = SketchController(document: SketchDocument(elements: [visible, hiddenAtTime]))

        let selected = controller.selectElement(
            at: SketchPoint(x: 0.5, y: 0.5),
            time: 1,
            canvasSize: CGSize(width: 1_280, height: 720),
            projectCanvasWidth: 3_840
        )

        #expect(selected == visible.id)
    }
}
