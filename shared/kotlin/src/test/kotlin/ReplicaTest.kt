package dartscore.minihub

import java.util.UUID
import kotlinx.serialization.json.*
import kotlinx.serialization.encodeToString
import org.junit.Assert.*
import org.junit.Test

class ReplicaTest {
    private val id = UUID.randomUUID().toString()
    private fun data(name: String) = buildJsonObject { put("name", name) }
    private fun row(n: Long, name: String?) = Delta(n,id,n,"profiles",name?.let { data(it) })

    @Test fun staleEdit() {
        val initial = Replica().accept(listOf(row(1,"A"))).stage("profiles", id, data("B"))
        val edit = initial.edits.values.single()
        val clash = initial.accept(listOf(row(2,"C")))
        assertEquals(edit, clash.conflicts.values.single())
        assertThrows(IllegalArgumentException::class.java) { clash.resolve(edit,1,true) }
        val retry = clash.resolve(edit,2,true)
        assertEquals(2L, retry.edits.values.single().base)
        assertNotEquals(edit.op, retry.edits.values.single().op)
        assertTrue(retry.accept(listOf(row(3,"B"))).edits.isEmpty())
        assertTrue(clash.resolve(edit,2,false).edits.isEmpty())
    }

    @Test fun durableDelete() {
        val pending = Replica().accept(listOf(row(1,"A"))).stage("profiles",id,null)
        val restored = Json.decodeFromString<Replica>(Json.encodeToString(pending))
        assertEquals(pending, restored)
        assertTrue(Json.encodeToString(restored.edits.values.single()).contains("\"payload\":null"))
        assertTrue(restored.accept(listOf(row(2,null))).edits.isEmpty())
    }

    @Test fun statisticsContract() {
        val text = """{"mode":"Cricket","player":"name/demo","name":"demo","count":1,
            "metrics":{"MPR":3.5},"trend":"mpr","history":[3.5],
            "targets":[{"target":"20","hits":2,"attempts":3}]}"""
        val value = Json.decodeFromString<ModeStats>(text)
        assertEquals(3.5, value.metrics["MPR"])
        assertEquals(3L,value.targets.single().attempts)
    }

    @Test fun rejectGaps() {
        assertThrows(IllegalArgumentException::class.java) { Replica().accept(listOf(row(2,"B"))) }
    }
}
