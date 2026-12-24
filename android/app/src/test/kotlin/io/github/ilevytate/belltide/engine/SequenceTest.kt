package io.github.ilevytate.belltide.engine

import org.junit.Assert.*
import org.junit.Test

class SequenceTest {
    private val manual = holdRest(rounds = 2).copy(manualAdvance = true)

    @Test
    fun lateWakeWaitsAtFirstBoundaryAndOnlyLogsActiveTime() {
        val engine = TimerEngine()
        engine.start(manual, 0)
        assertTrue(engine.tick(9_999).isEmpty())
        val effects = engine.tick(95_000)
        assertEquals(10_000L, effects.filterIsInstance<EngineEffect.SegmentEnded>().single().endMs)
        assertTrue(effects.sounds().isEmpty())
        assertNull(engine.nextWakeAt())
        val ready = engine.snapshots(95_000).single()
        assertTrue(ready.waiting && ready.paused)
        assertEquals("Rest", ready.stepLabel)
        assertEquals(30_000L, ready.stepRemainingMs)

        val restored = TimerEngine()
        restored.restore(EngineJson.parseRunning(EngineJson.runningToJson(engine.all)), 100_000)
        assertEquals(listOf("wood"), restored.resume("stretch", 110_000).sounds())
        assertEquals(140_000L, restored.nextWakeAt())
        restored.tick(140_000)
        assertEquals(2L, restored.snapshots(140_000).single().round)
        assertTrue(restored.skip("stretch", 141_000).sounds().isEmpty())
        assertEquals(listOf("wood"), restored.resume("stretch", 150_000).sounds())
        assertEquals(listOf("stretch"), restored.tick(180_000).finished())
    }

    @Test
    fun skipWhileRunningBypassesWaitAndRestoreHonoursNextStop() {
        val engine = TimerEngine()
        engine.start(manual, 0)
        assertEquals(listOf("wood"), engine.skip("stretch", 500).sounds())
        val restored = TimerEngine()
        restored.restore(EngineJson.parseRunning(EngineJson.runningToJson(engine.all)), 90_000)
        val ready = restored.snapshots(90_000).single()
        assertTrue(ready.waiting)
        assertEquals(2L, ready.round)
        assertEquals("Hold", ready.stepLabel)
    }

    @Test
    fun linkedSequencesKeepOneCardAndTaskAcrossRestoreAndLateHandoff() {
        val engine = TimerEngine()
        val task = TaskLink("task", "team", "Project")
        val config = holdRest(rounds = 1).copy(
            task = task, following = listOf(holdRest(rounds = 1, id = "second"), focusBreak(rounds = 1)),
        )
        engine.start(config, 0)
        val restored = TimerEngine()
        restored.restore(EngineJson.parseRunning(EngineJson.runningToJson(engine.all)), 43_000)
        assertEquals(50_000L, restored.nextWakeAt())
        assertTrue(restored.tick(80_500).finished().isEmpty())
        assertEquals("Focus", restored.snapshots(80_500).single().stepLabel)
        val effects = restored.tick(240_000)
        assertEquals(listOf("stretch"), effects.finished())
        val segment = effects.filterIsInstance<EngineEffect.SegmentEnded>().single()
        assertEquals(task, segment.config.task)
        assertEquals(0L, segment.startMs)
        assertEquals(240_000L, segment.endMs)
    }

    @Test
    fun pausedSkipIntoLinkedSequenceStaysSilentAndPaused() {
        val engine = TimerEngine()
        engine.start(holdRest(rounds = 1).copy(following = listOf(focusBreak())), 0)
        engine.pause("stretch", 500)
        engine.skip("stretch", 600)
        assertTrue(engine.skip("stretch", 700).sounds().isEmpty())
        assertNull(engine.nextWakeAt())
        assertEquals("Focus", engine.snapshots(800).single().stepLabel)
        engine.resume("stretch", 900)
        assertEquals(60_900L, engine.nextWakeAt())
    }
}
