//
//  keywaseTests.swift
//  keywaseTests
//
//  Created by Keywase  on 13/09/2026.
//

import Foundation
import Testing
@testable import keywase

struct keywaseTests {

    @Test func compositionPlanPreservesTrimAndGaps() {
        let mediaID = UUID()
        let firstClip = TimelineClip(
            mediaID: mediaID,
            name: "First",
            icon: "film",
            track: .video,
            startTime: 0,
            sourceStartTime: 2,
            duration: 5,
            maximumDuration: 20
        )
        let secondClip = TimelineClip(
            mediaID: mediaID,
            name: "Second",
            icon: "film",
            track: .video,
            startTime: 8,
            sourceStartTime: 10,
            duration: 2,
            maximumDuration: 20
        )

        let plan = TimelineCompositionPlan(
            clips: [secondClip, firstClip]
        )

        #expect(plan.segments.map { $0.timelineStart } == [0, 8])
        #expect(plan.segments.map { $0.sourceStart } == [2, 10])
        #expect(plan.segments.map { $0.duration } == [5, 2])
        #expect(plan.duration == 10)
    }

    @Test func compositionPlanFollowsSplitAndDeleteCommands() {
        let mediaID = UUID()
        let originalClip = TimelineClip(
            mediaID: mediaID,
            name: "Source",
            icon: "film",
            track: .video,
            startTime: 0,
            sourceStartTime: 0,
            duration: 10,
            maximumDuration: 10
        )
        var firstHalf = originalClip
        firstHalf.duration = 4
        let secondHalf = TimelineClip(
            mediaID: mediaID,
            name: "Source",
            icon: "film",
            track: .video,
            startTime: 4,
            sourceStartTime: 4,
            duration: 6,
            maximumDuration: 10
        )
        var state = TimelineProjectState(
            clips: [originalClip],
            selectedClipID: originalClip.id,
            playheadTime: 4
        )

        SplitTimelineClipCommand(
            firstClip: firstHalf,
            secondClip: secondHalf
        ).apply(to: &state)

        var plan = TimelineCompositionPlan(clips: state.clips)
        #expect(plan.segments.count == 2)
        #expect(plan.segments[1].sourceStart == 4)
        #expect(plan.duration == 10)

        DeleteTimelineClipCommand(clipID: secondHalf.id).apply(to: &state)
        plan = TimelineCompositionPlan(clips: state.clips)
        #expect(plan.segments.count == 1)
        #expect(plan.duration == 4)
    }

}
