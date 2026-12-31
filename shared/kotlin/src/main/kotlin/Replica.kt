package dartscore.minihub

import java.util.UUID
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import retrofit2.HttpException

private fun key(kind: String, id: String) = kind + "/" + UUID.fromString(id)

@Serializable
data class Replica(
    val cursor: Long = 0,
    val heads: Map<String, Delta> = emptyMap(),
    val edits: Map<String, Change> = emptyMap(),
    val decisions: List<Decision> = emptyList()
) {
    @Serializable data class Decision(val head: Delta?, val local: Change)
    val conflicts get() = edits.filter { (k, edit) -> edit.base != (heads[k]?.revision ?: 0L) }

    fun stage(kind: String, id: String, payload: JsonObject?): Replica {
        val k = key(kind, id)
        val head = heads[k]
        require(k !in edits) { "Resolve pending edit first" }
        if (head?.payload == payload) return this
        require(head == null || payload == null || kind !in setOf("matches", "modeResults"))
        val change = Change(UUID.randomUUID().toString(), id, head?.revision ?: 0L, kind, payload)
        return copy(edits = edits + (k to change))
    }

    fun accept(page: List<Delta>): Replica {
        val next = heads.toMutableMap()
        val queue = edits.toMutableMap()
        var seq = cursor
        for (row in page) {
            val k = key(row.kind, row.id)
            require(row.seq == seq + 1 && row.revision == (next[k]?.revision ?: 0L) + 1)
            next[k] = row
            if (queue[k]?.payload == row.payload) queue.remove(k)
            seq = row.seq
        }
        return copy(cursor = seq, heads = next, edits = queue)
    }

    fun resolve(expected: Change, revision: Long, keepLocal: Boolean): Replica {
        val k = key(expected.kind, expected.id)
        require(edits[k] == expected && (heads[k]?.revision ?: 0L) == revision)
        val result = copy(edits = edits - k, decisions = decisions + Decision(heads[k], expected))
        return if (keepLocal) result.stage(expected.kind, expected.id, expected.payload) else result
    }
}

// Call with one writer and persist the staged replica before starting network work.
suspend fun MiniHub.synchronize(start: Replica, persist: suspend (Replica) -> Unit): Replica {
    var state = start
    suspend fun drain() {
        do {
            val page = pull(state.cursor)
            if (page.isEmpty()) break
            state = state.accept(page)
            persist(state)
        } while (page.size == 100)
    }
    drain()
    val blocked = state.conflicts.keys
    for ((k, edit) in state.edits) {
        if (k in blocked) continue
        try {
            push(listOf(edit))
        } catch (error: HttpException) {
            if (error.code() != 409) throw error
        }
    }
    drain()
    return state
}
