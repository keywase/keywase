import Observation
import SwiftUI

/// Only layout expansion is read by the workspace. Pet artwork owns the other reads.
@MainActor
@Observable
final class EditorPanelMotion {
  private(set) var toolPanelExpansion: CGFloat = 0
  private(set) var animatedTool: EditorTool?
  private(set) var seamBend: CGFloat = 0
  private(set) var seamGap: CGFloat = 0
  private(set) var petPressure: CGFloat = 0
  private(set) var petRetreat: CGFloat = 0
  private(set) var petOpacity: Double = 0
  private(set) var travellingPetTool: EditorTool?
  private(set) var petDiveProgress: CGFloat = 1
  private(set) var petTravelOpacity: Double = 0
  private(set) var petTravelTilt: Double = 0
  private(set) var receivingPetTool: EditorTool?
  private(set) var petReceptionPulse: CGFloat = 0
  @ObservationIgnored private var task: Task<Void, Never>?

  func settle(isOpen: Bool) {
    task?.cancel()
    task = nil
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      let target: CGFloat = isOpen ? 1 : 0
      if toolPanelExpansion != target { toolPanelExpansion = target }
      resetArtwork()
    }
  }

  func open(tool: EditorTool, reduceMotion: Bool) {
    settle(isOpen: false)
    guard !reduceMotion else {
      toolPanelExpansion = 1
      return
    }
    animatedTool = tool
    petOpacity = 1
    petPressure = 1
    seamGap = 64
    seamBend = 20
    // Panel movement starts on the click; artwork runs alongside it.
    withAnimation(EditorMotionTokens.panel(reduceMotion: false)) {
      toolPanelExpansion = 1
      seamBend = 0
      seamGap = 0
    }
    task = Task { @MainActor [weak self] in
      do {
        try await Task.sleep(for: .seconds(EditorMotionTokens.panelDuration))
        guard !Task.isCancelled, let self else { return }
        withAnimation(EditorMotionTokens.feedback(reduceMotion: false)) {
          self.petPressure = 0
          self.petRetreat = 12
          self.petOpacity = 0
        }
        try await Task.sleep(for: .seconds(EditorMotionTokens.feedbackDuration))
        guard !Task.isCancelled else { return }
        self.resetArtwork()
        self.task = nil
      } catch {}
    }
  }

  func close(reduceMotion: Bool) {
    task?.cancel()
    task = nil
    resetArtwork()
    withAnimation(EditorMotionTokens.panel(reduceMotion: reduceMotion)) {
      toolPanelExpansion = 0
    }
  }

  func switchTool(from previous: EditorTool, to tool: EditorTool, reduceMotion: Bool) {
    let origin = travellingPetTool ?? previous
    // Finish any interrupted reveal, but never replay it for a tool switch.
    settle(isOpen: true)
    guard !reduceMotion else { return }
    travellingPetTool = origin
    petDiveProgress = 0
    petTravelOpacity = 1
    task = Task { @MainActor [weak self] in
      do {
        // Let the source icon mount before starting matched geometry.
        // Tool content has already changed synchronously in EditorView.
        try await Task.sleep(for: .milliseconds(16))
        guard !Task.isCancelled, let self else { return }
        withAnimation(EditorMotionTokens.panel(reduceMotion: false)) {
          self.travellingPetTool = tool
        }
        try await Task.sleep(for: .seconds(EditorMotionTokens.panelDuration))
        guard !Task.isCancelled else { return }
        self.receivingPetTool = tool
        withAnimation(EditorMotionTokens.feedback(reduceMotion: false)) {
          self.petDiveProgress = 1
          self.petTravelOpacity = 0
          self.petReceptionPulse = 1
        }
        try await Task.sleep(for: .seconds(EditorMotionTokens.feedbackDuration))
        guard !Task.isCancelled else { return }
        self.resetArtwork()
        self.task = nil
      } catch {}
    }
  }

  private func resetArtwork() {
    animatedTool = nil
    seamBend = 0
    seamGap = 0
    petPressure = 0
    petRetreat = 0
    petOpacity = 0
    travellingPetTool = nil
    receivingPetTool = nil
    petDiveProgress = 1
    petTravelOpacity = 0
    petTravelTilt = 0
    petReceptionPulse = 0
  }
}
