package io.github.ilevytate.belltide.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TimerEngineTest {
    private val t0 = 1_000_000L

    /** Drives the engine the way the service does: tick at every requested wake-up. */
    private fun runUntil(engine: TimerEngine, end: Long): List<Pair<Long, String>> {
        val played = mutableListOf<Pair<Long, String>>()
        while (true) {
            val next = engine.nextWakeAt() ?: break
            if (next > end) break
            engine.tick(next).sounds().forEach { played += (next - t0) to it }
        }
        return played
    }

    @Test
    fun startWithStartChimePlaysImmediately() {
        val engine = TimerEngine()
        val effects = engine.start(holdRest(startChime = true), t0)
        assertEquals(listOf("bell"), effects.sounds())
        assertEquals(t0 + 10_000, engine.nextWakeAt())
    }

    @Test
    fun intervalChimesAtEachInterval() {
        val engine = TimerEngine()
        assertTrue(engine.start(interval(everyMs = 300_000), t0).sounds().isEmpty())
        val played = runUntil(engine, t0 + 1_000_000)
        assertEquals(listOf(300_000L, 600_000L, 900_000L), played.map { it.first })
        assertTrue(played.all { it.second == "bowl" })
    }

    @Test
    fun finiteIntervalStopsAfterItsChimes() {
        val engine = TimerEngine()
        engine.start(interval(everyMs = 60_000, rounds = 3), t0)
        val played = runUntil(engine, t0 + 1_000_000)
        assertEquals(listOf(60_000L, 120_000L, 180_000L), played.map { it.first })
        assertTrue(engine.isEmpty)
    }

    @Test
    fun sequenceRunsAllRoundsThenFinishes() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 2, leadInMs = 5_000), t0)
        val played = runUntil(engine, t0 + 1_000_000)
        assertEquals(
            listOf(
                5_000L to "bell", 15_000L to "wood",
                45_000L to "bell", 55_000L to "wood",
                85_000L to "gong",
            ),
            played,
        )
        assertTrue(engine.isEmpty)
        assertNull(engine.nextWakeAt())
    }

    @Test
    fun finishEmitsFinishedEffect() {
        val engine = TimerEngine()
        engine.start(interval(everyMs = 1_000, rounds = 1, id = "a"), t0)
        val effects = engine.tick(t0 + 1_000)
        assertEquals(listOf("a"), effects.finished())
    }

    @Test
    fun pauseFreezesAndResumeShiftsSchedule() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 1), t0)
        assertTrue(engine.pause("stretch", t0 + 4_000).isNotEmpty())
        assertNull(engine.nextWakeAt())
        assertFalse(engine.hasActive)
        // Remaining time does not change while paused.
        assertEquals(6_000, engine.snapshots(t0 + 60_000).single().stepRemainingMs)

        assertTrue(engine.resume("stretch", t0 + 64_000).isNotEmpty())
        assertEquals(t0 + 70_000, engine.nextWakeAt())
        assertEquals(listOf("wood"), engine.tick(t0 + 70_000).sounds())
    }

    @Test
    fun lateTickPlaysOnlyTheLatestChime() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 10, startChime = false), t0)
        // The device stalled through several boundaries; only the current step chimes.
        val effects = engine.tick(t0 + 51_000)
        assertEquals(listOf("wood"), effects.sounds())
        assertEquals(t0 + 80_000, engine.nextWakeAt())
    }

    @Test
    fun veryLateTickIsSilentButKeepsSchedule() {
        val engine = TimerEngine(maxLatenessMs = 5_000)
        engine.start(holdRest(rounds = 10, startChime = false), t0)
        val effects = engine.tick(t0 + 22_000)
        assertTrue(effects.sounds().isEmpty())
        assertEquals(t0 + 40_000, engine.nextWakeAt())
    }

    @Test
    fun slightlyEarlyTickWithinToleranceCounts() {
        val engine = TimerEngine(toleranceMs = 15)
        engine.start(holdRest(startChime = false), t0)
        assertEquals(listOf("wood"), engine.tick(t0 + 9_990).sounds())
    }

    @Test
    fun earlyTickOutsideToleranceWaits() {
        val engine = TimerEngine(toleranceMs = 15)
        engine.start(holdRest(startChime = false), t0)
        assertTrue(engine.tick(t0 + 9_900).isEmpty())
        assertEquals(t0 + 10_000, engine.nextWakeAt())
    }

    @Test
    fun skipJumpsToNextStepAndChimes() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 2, startChime = false), t0)
        val effects = engine.skip("stretch", t0 + 3_000)
        assertEquals(listOf("wood"), effects.sounds())
        val snap = engine.snapshots(t0 + 3_000).single()
        assertEquals(1, snap.stepIndex)
        assertEquals(30_000, snap.stepRemainingMs)
        assertEquals(t0 + 33_000, engine.nextWakeAt())
    }

    @Test
    fun previousRestartsThePriorRoundWithoutReplayingAnOldChime() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 2), t0)
        engine.tick(t0 + 39_990)

        val now = t0 + 39_995
        assertEquals(listOf("wood"), engine.navigate("stretch", now).sounds())
        val snapshot = engine.snapshots(now).single()
        assertEquals(1L, snapshot.round)
        assertEquals(1, snapshot.stepIndex)
        assertEquals(30_000L, snapshot.stepRemainingMs)
        assertEquals(now + 30_000, engine.nextWakeAt())
        assertTrue(engine.tick(now).sounds().isEmpty())
        assertEquals(listOf("bell"), engine.tick(now + 30_000).sounds())
    }

    @Test
    fun jumpingBackIntoABreakResetsItsRepeatChimesAndKeepsActualTime() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        engine.tick(t0 + 60_000)
        engine.tick(t0 + 90_000)
        engine.tick(t0 + 160_000)

        val now = t0 + 162_000
        assertEquals(listOf("double"), engine.navigate("focus", now, stepIndex = 1).sounds())
        assertEquals(2L, engine.snapshots(now).single().round)
        assertEquals(now + 30_000, engine.nextWakeAt())
        assertTrue(engine.tick(now).sounds().isEmpty())
        assertEquals(listOf("soft"), engine.tick(now + 30_000).sounds())

        val back = now + 35_000
        assertTrue(engine.navigate("focus", back).sounds().isEmpty())
        assertEquals(listOf("double"), engine.navigate("focus", back, stepIndex = 1).sounds())
        assertEquals(back + 30_000, engine.nextWakeAt())
        val segment = engine.stop("focus", back + 1_000).segments().single()
        assertEquals(t0, segment.startMs)
        assertEquals(back + 1_000, segment.endMs)
    }

    @Test
    fun pausedJumpOutOfLeadInStartsTheSelectedSectionSilently() {
        val engine = TimerEngine()
        engine.start(holdRest(leadInMs = 5_000), t0)
        engine.pause("stretch", t0 + 1_000)

        val now = t0 + 10_000
        assertTrue(engine.navigate("stretch", now, stepIndex = 1).sounds().isEmpty())
        assertTrue(engine.snapshots(now).single().paused)
        assertEquals("Rest", engine.snapshots(now).single().stepLabel)
        assertEquals(30_000L, engine.snapshots(now).single().stepRemainingMs)
        assertNull(engine.nextWakeAt())
        engine.resume("stretch", now + 1_000)
        assertTrue(engine.tick(now + 1_000).sounds().isEmpty())
        assertEquals(now + 31_000, engine.nextWakeAt())
    }

    @Test
    fun navigationIgnoresUnavailableDestinations() {
        val engine = TimerEngine()
        engine.start(holdRest(), t0)
        engine.start(interval(), t0)
        assertTrue(engine.navigate("stretch", t0 + 1_000).isEmpty())
        assertTrue(engine.navigate("stretch", t0 + 1_000, stepIndex = 0).isEmpty())
        assertTrue(engine.navigate("stretch", t0 + 1_000, stepIndex = 2).isEmpty())
        assertTrue(engine.navigate("mindful", t0 + 1_000, stepIndex = 0).isEmpty())
        assertEquals(9_000L, engine.snapshots(t0 + 1_000).first().stepRemainingMs)
    }

    @Test
    fun restoredJumpKeepsItsDestinationAndDoesNotReplayTheEntryChime() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        val now = t0 + 5_000
        engine.navigate("focus", now, stepIndex = 1)

        val restored = TimerEngine()
        restored.restore(EngineJson.parseRunning(EngineJson.runningToJson(engine.all)), now + 1_000)
        assertEquals("Break", restored.snapshots(now + 1_000).single().stepLabel)
        assertEquals(99_000L, restored.snapshots(now + 1_000).single().stepRemainingMs)
        assertTrue(restored.tick(now + 1_000).sounds().isEmpty())
        assertEquals(now + 30_000, restored.nextWakeAt())
    }

    @Test
    fun skipOutOfLeadInStartsFirstStep() {
        val engine = TimerEngine()
        engine.start(holdRest(leadInMs = 5_000), t0)
        assertEquals(listOf("bell"), engine.skip("stretch", t0 + 1_000).sounds())
        assertEquals(0, engine.snapshots(t0 + 1_000).single().stepIndex)
        assertFalse(engine.snapshots(t0 + 1_000).single().inLeadIn)
    }

    @Test
    fun skipOnLastStepFinishes() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 1), t0)
        engine.skip("stretch", t0 + 1_000) // to Rest
        val effects = engine.skip("stretch", t0 + 2_000) // past the end
        assertEquals(listOf("gong"), effects.sounds())
        assertEquals(listOf("stretch"), effects.finished())
        assertTrue(engine.isEmpty)
    }

    @Test
    fun skipWhilePausedIsSilentAndDoesNotReplayOnResume() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 2, startChime = false), t0)
        engine.pause("stretch", t0 + 2_000)
        assertTrue(engine.skip("stretch", t0 + 3_000).sounds().isEmpty())
        assertEquals(1, engine.snapshots(t0 + 3_000).single().stepIndex)
        engine.resume("stretch", t0 + 10_000)
        assertTrue(engine.tick(t0 + 10_000).sounds().isEmpty())
        assertEquals(t0 + 40_000, engine.nextWakeAt())
    }

    @Test
    fun timersRunSideBySide() {
        val engine = TimerEngine()
        engine.start(interval(everyMs = 20_000, id = "a"), t0)
        engine.start(holdRest(rounds = 0, startChime = false, id = "b"), t0)
        val played = runUntil(engine, t0 + 40_000)
        assertEquals(
            listOf(10_000L to "wood", 20_000L to "bowl", 40_000L to "bowl", 40_000L to "bell"),
            played,
        )
        assertEquals(2, engine.snapshots(t0).size)
    }

    @Test
    fun startingAgainRestartsTheSameTimer() {
        val engine = TimerEngine()
        engine.start(holdRest(), t0)
        engine.start(holdRest(), t0 + 7_000)
        val snap = engine.snapshots(t0 + 7_000).single()
        assertEquals(0, snap.activeMs)
    }

    @Test
    fun stopRemovesTimer() {
        val engine = TimerEngine()
        engine.start(holdRest(), t0)
        assertTrue(engine.stop("stretch", t0).isNotEmpty())
        assertTrue(engine.isEmpty)
        assertTrue(engine.stop("stretch", t0).isEmpty())
    }

    @Test
    fun restoreCatchesUpSilently() {
        val engine = TimerEngine()
        val restored = RunningTimer(holdRest(rounds = 5), anchorMs = t0)
        val effects = engine.restore(listOf(restored), t0 + 52_000)
        assertTrue(effects.isEmpty())
        assertTrue(engine.tick(t0 + 52_000).sounds().isEmpty())
        assertEquals(t0 + 80_000, engine.nextWakeAt())
    }

    @Test
    fun restoreDropsTimersThatEndedMeanwhile() {
        val engine = TimerEngine()
        val restored = RunningTimer(holdRest(rounds = 1), anchorMs = t0)
        val effects = engine.restore(listOf(restored), t0 + 600_000)
        assertEquals(listOf("stretch"), effects.finished())
        assertTrue(engine.isEmpty)
    }

    @Test
    fun restoreKeepsPausedTimersPaused() {
        val engine = TimerEngine()
        val restored = RunningTimer(holdRest(rounds = 1), anchorMs = t0, pausedAtMs = t0 + 4_000)
        engine.restore(listOf(restored), t0 + 600_000)
        val snap = engine.snapshots(t0 + 600_000).single()
        assertTrue(snap.paused)
        assertEquals(6_000, snap.stepRemainingMs)
    }

    @Test
    fun snapshotReportsRoundsAndRemaining() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 3, leadInMs = 5_000), t0)
        val lead = engine.snapshots(t0 + 1_000).single()
        assertTrue(lead.inLeadIn)
        assertEquals(4_000, lead.stepRemainingMs)
        assertEquals(124_000, lead.totalRemainingMs)

        val s = engine.snapshots(t0 + 57_000).single()
        assertEquals("Rest", s.stepLabel)
        assertEquals(2, s.round)
        assertEquals(3, s.rounds)
        assertEquals(28_000, s.stepRemainingMs)
        assertEquals(68_000, s.totalRemainingMs)
    }

    @Test
    fun infiniteSnapshotHasNoTotal() {
        val engine = TimerEngine()
        engine.start(interval(), t0)
        assertEquals(-1, engine.snapshots(t0 + 1).single().totalRemainingMs)
    }

    private fun List<EngineEffect>.segments() =
        filterIsInstance<EngineEffect.SegmentEnded>().map { (it.startMs - t0) to (it.endMs - t0) }

    @Test
    fun pauseAndStopReportRunningSegments() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 0), t0)
        assertEquals(listOf(0L to 4_000L), engine.pause("stretch", t0 + 4_000).segments())
        // A paused timer has no open segment to close.
        assertTrue(engine.pause("stretch", t0 + 5_000).isEmpty())
        engine.resume("stretch", t0 + 60_000)
        assertEquals(listOf(60_000L to 75_000L), engine.stop("stretch", t0 + 75_000).segments())
    }

    @Test
    fun skippingKeepsTheSegmentOpen() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 0), t0)
        assertTrue(engine.skip("stretch", t0 + 2_000).segments().isEmpty())
        assertEquals(listOf(0L to 9_000L), engine.stop("stretch", t0 + 9_000).segments())
    }

    @Test
    fun finishLogsUpToTheScheduledEnd() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 1), t0)
        // The wake-up came 300 ms late; the segment still ends at 40 s.
        val effects = engine.tick(t0 + 40_300)
        assertEquals(listOf(0L to 40_000L), effects.segments())
        assertEquals(listOf("stretch"), effects.finished())
    }

    @Test
    fun restartingARunningTimerClosesItsSegment() {
        val engine = TimerEngine()
        engine.start(holdRest(), t0)
        assertEquals(listOf(0L to 7_000L), engine.start(holdRest(), t0 + 7_000).segments())
    }

    @Test
    fun stopAllAndPauseAllCloseEverySegment() {
        val engine = TimerEngine()
        engine.start(interval(id = "a"), t0)
        engine.start(holdRest(id = "b"), t0 + 1_000)
        assertEquals(2, engine.pauseAll(t0 + 5_000).segments().size)
        engine.resumeAll(t0 + 6_000)
        assertEquals(listOf(6_000L to 8_000L, 6_000L to 8_000L), engine.stopAll(t0 + 8_000).segments())
        assertTrue(engine.isEmpty)
    }

    @Test
    fun restoredTimerThatFinishedMeanwhileLogsItsTime() {
        val engine = TimerEngine()
        val restored = RunningTimer(holdRest(rounds = 1), anchorMs = t0, segmentStartMs = t0)
        val effects = engine.restore(listOf(restored), t0 + 600_000)
        assertEquals(listOf(0L to 40_000L), effects.segments())
    }

    @Test
    fun restoredRunningTimerKeepsItsSegment() {
        val engine = TimerEngine()
        val restored = RunningTimer(holdRest(rounds = 0), anchorMs = t0, segmentStartMs = t0)
        engine.restore(listOf(restored), t0 + 30_000)
        assertEquals(listOf(0L to 50_000L), engine.stop("stretch", t0 + 50_000).segments())
    }

    // Chimes inside a step: a quiet Focus, then a Break that rings every 30 s.

    @Test
    fun quietStepStaysSilentAndRingingStepChimesOnItsBeat() {
        val engine = TimerEngine()
        assertTrue(engine.start(focusBreak(rounds = 1), t0).sounds().isEmpty())
        assertEquals(t0 + 60_000, engine.nextWakeAt())
        val played = runUntil(engine, t0 + 1_000_000)
        assertEquals(
            listOf(
                60_000L to "double",
                90_000L to "soft", 120_000L to "soft", 150_000L to "soft",
                160_000L to "gong",
            ),
            played,
        )
        assertTrue(engine.isEmpty)
    }

    @Test
    fun inStepChimesRestartEachRound() {
        val engine = TimerEngine()
        engine.start(focusBreak(rounds = 0), t0)
        val played = runUntil(engine, t0 + 330_000)
        assertEquals(
            listOf(
                60_000L to "double", 90_000L to "soft", 120_000L to "soft", 150_000L to "soft",
                220_000L to "double", 250_000L to "soft", 280_000L to "soft", 310_000L to "soft",
            ),
            played,
        )
    }

    @Test
    fun aChimeThatWouldLandOnTheStepEndIsLeftOut() {
        val engine = TimerEngine()
        engine.start(focusBreak(rounds = 1, breakMs = 90_000), t0)
        val played = runUntil(engine, t0 + 1_000_000)
        // 30 s and 60 s into the break; at 90 s the finish sound plays instead.
        assertEquals(
            listOf(60_000L to "double", 90_000L to "soft", 120_000L to "soft", 150_000L to "gong"),
            played,
        )
    }

    @Test
    fun lateTickPlaysOnlyTheLatestInStepChime() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        // Stalled through the break's start and its first chime: only the chime sounds.
        val effects = engine.tick(t0 + 91_000)
        assertEquals(listOf("soft"), effects.sounds())
        assertEquals(1, engine.snapshots(t0 + 91_000).single().stepIndex)
        assertEquals(t0 + 120_000, engine.nextWakeAt())
    }

    @Test
    fun veryLateInStepChimeIsSilentButKeepsTheBeat() {
        val engine = TimerEngine(maxLatenessMs = 5_000)
        engine.start(focusBreak(), t0)
        assertEquals(listOf("double"), engine.tick(t0 + 60_000).sounds())
        assertTrue(engine.tick(t0 + 97_000).sounds().isEmpty())
        assertEquals(t0 + 120_000, engine.nextWakeAt())
        assertEquals(listOf("soft"), engine.tick(t0 + 120_000).sounds())
    }

    @Test
    fun pauseAndResumeKeepTheInStepBeat() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        engine.tick(t0 + 60_000)
        engine.pause("focus", t0 + 75_000)
        assertNull(engine.nextWakeAt())
        engine.resume("focus", t0 + 200_000)
        // 15 s of the 30 s gap were left when it paused.
        assertEquals(t0 + 215_000, engine.nextWakeAt())
        assertEquals(listOf("soft"), engine.tick(t0 + 215_000).sounds())
    }

    @Test
    fun skippingIntoARingingStepStartsItsBeatFromThere() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        assertEquals(listOf("double"), engine.skip("focus", t0 + 10_000).sounds())
        assertEquals(t0 + 40_000, engine.nextWakeAt())
        assertEquals(listOf("soft"), engine.tick(t0 + 40_000).sounds())
    }

    @Test
    fun skippingOutOfARingingStepDropsItsRemainingChimes() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        engine.tick(t0 + 60_000)
        // Back to the quiet Focus step, which has no sound of its own.
        assertTrue(engine.skip("focus", t0 + 65_000).sounds().isEmpty())
        assertEquals(t0 + 125_000, engine.nextWakeAt())
        // The next Break starts a full Focus later, with no soft chimes before it.
        assertEquals(listOf(125_000L to "double"), runUntil(engine, t0 + 125_000))
    }

    @Test
    fun skipWhilePausedIntoARingingStepDoesNotReplayOnResume() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        engine.pause("focus", t0 + 5_000)
        assertTrue(engine.skip("focus", t0 + 6_000).sounds().isEmpty())
        engine.resume("focus", t0 + 50_000)
        assertTrue(engine.tick(t0 + 50_000).sounds().isEmpty())
        assertEquals(t0 + 80_000, engine.nextWakeAt())
    }

    @Test
    fun restoreDoesNotReplayInStepChimes() {
        val engine = TimerEngine()
        val restored = RunningTimer(focusBreak(), anchorMs = t0)
        engine.restore(listOf(restored), t0 + 95_000)
        assertTrue(engine.tick(t0 + 95_000).sounds().isEmpty())
        assertEquals(t0 + 120_000, engine.nextWakeAt())
    }

    @Test
    fun inStepChimesRunBesideAnotherTimer() {
        val engine = TimerEngine()
        engine.start(focusBreak(), t0)
        engine.start(interval(everyMs = 45_000, id = "a"), t0)
        val played = runUntil(engine, t0 + 125_000)
        assertEquals(
            listOf(
                45_000L to "bowl", 60_000L to "double", 90_000L to "soft",
                90_000L to "bowl", 120_000L to "soft",
            ),
            played,
        )
    }
}
