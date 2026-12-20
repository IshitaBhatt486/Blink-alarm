package app.blink.stillup.engine

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import org.json.JSONObject

/** All persistent state. The only class that talks to SQLite. */
class Store(context: Context) : SQLiteOpenHelper(context, "nudge.db", null, 1) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE nudge(id TEXT PRIMARY KEY, json TEXT NOT NULL, enabled INTEGER NOT NULL,
            next_local TEXT, next_fire INTEGER, last_date TEXT, created INTEGER NOT NULL)""")
        db.execSQL("""CREATE TABLE session(id INTEGER PRIMARY KEY AUTOINCREMENT, nudge_id TEXT NOT NULL, name TEXT NOT NULL,
            state TEXT NOT NULL, scheduled_at INTEGER NOT NULL, deadline INTEGER NOT NULL, deadline_elapsed INTEGER NOT NULL,
            boot INTEGER NOT NULL, resolved_at INTEGER, active INTEGER NOT NULL, shown INTEGER NOT NULL)""")
        db.execSQL("""CREATE TABLE occurrence(id INTEGER PRIMARY KEY AUTOINCREMENT, session_id INTEGER, nudge_id TEXT,
            branch TEXT, spec TEXT NOT NULL, local TEXT NOT NULL, fire_at INTEGER NOT NULL, last_date TEXT,
            state TEXT NOT NULL, changed_at INTEGER NOT NULL)""")
        db.execSQL("CREATE INDEX occurrence_state ON occurrence(state, fire_at)")
        db.execSQL("CREATE INDEX session_nudge ON session(nudge_id, state)")
        db.execSQL("CREATE TABLE setting(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit

    fun <T> tx(block: () -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try { return block().also { db.setTransactionSuccessful() } } finally { db.endTransaction() }
    }

    private fun <T> query(sql: String, vararg args: Any, map: (Cursor) -> T): List<T> =
        writableDatabase.rawQuery(sql, args.map { it.toString() }.toTypedArray()).use { c ->
            buildList { while (c.moveToNext()) add(map(c)) }
        }
    private fun Cursor.str(n: String): String? = getString(getColumnIndexOrThrow(n))
    private fun Cursor.long(n: String): Long = getLong(getColumnIndexOrThrow(n))
    private fun Cursor.longOrNull(n: String): Long? = getColumnIndexOrThrow(n).let { if (isNull(it)) null else getLong(it) }

    // --- Nudges

    private fun nudge(c: Cursor) = Nudge.from(JSONObject(c.str("json")!!)).copy(
        enabled = c.long("enabled") == 1L, nextLocal = c.str("next_local"),
        nextFire = c.longOrNull("next_fire"), lastDate = c.str("last_date"),
    )
    fun nudges() = query("SELECT * FROM nudge ORDER BY created, rowid", map = ::nudge)
    fun nudge(id: String) = query("SELECT * FROM nudge WHERE id=?", id, map = ::nudge).firstOrNull()

    fun put(n: Nudge, now: Long) {
        val v = ContentValues().apply {
            put("json", n.toJson().toString()); put("enabled", n.enabled); put("next_local", n.nextLocal)
            put("next_fire", n.nextFire); put("last_date", n.lastDate)
        }
        if (writableDatabase.update("nudge", v, "id=?", arrayOf(n.id)) == 0) {
            v.put("id", n.id); v.put("created", now)
            writableDatabase.insertOrThrow("nudge", null, v)
        }
    }
    fun deleteNudge(id: String) { writableDatabase.delete("nudge", "id=?", arrayOf(id)) }

    // --- Sessions

    private fun session(c: Cursor) = Session(
        c.long("id"), c.str("nudge_id")!!, c.str("name")!!, SessionState.valueOf(c.str("state")!!), c.long("scheduled_at"),
        c.long("deadline"), c.long("deadline_elapsed"), c.long("boot").toInt(), c.longOrNull("resolved_at"),
        c.long("active") == 1L, c.long("shown") == 1L,
    )
    fun session(id: Long) = query("SELECT * FROM session WHERE id=?", id, map = ::session).firstOrNull()
    fun pending() = query("SELECT * FROM session WHERE state='PENDING' ORDER BY id", map = ::session)
    fun activeSession(nudgeId: String) =
        query("SELECT * FROM session WHERE nudge_id=? AND active=1 ORDER BY id DESC LIMIT 1", nudgeId, map = ::session).firstOrNull()
    fun history(limit: Int) = query("SELECT * FROM session ORDER BY id DESC LIMIT ?", limit, map = ::session)

    fun addSession(s: Session): Session {
        val id = writableDatabase.insertOrThrow("session", null, ContentValues().apply {
            put("nudge_id", s.nudgeId); put("name", s.name); put("state", s.state.name); put("scheduled_at", s.scheduledAt)
            put("deadline", s.deadline); put("deadline_elapsed", s.deadlineElapsed); put("boot", s.boot)
            put("resolved_at", s.resolvedAt); put("active", s.active); put("shown", s.shown)
        })
        return s.copy(id = id)
    }

    /** The one place a nudge is decided: only a PENDING row can change, so only the first caller wins. */
    fun resolve(id: Long, to: SessionState, at: Long): Boolean {
        val v = ContentValues().apply { put("state", to.name); put("resolved_at", at) }
        return writableDatabase.update("session", v, "id=? AND state='PENDING'", arrayOf("$id")) == 1
    }
    fun setActive(nudgeId: String, sessionId: Long?) = writableDatabase.execSQL(
        "UPDATE session SET active=(id=?) WHERE nudge_id=? AND (active=1 OR id=?)", arrayOf<Any>(sessionId ?: -1, nudgeId, sessionId ?: -1))
    fun setDeadline(id: Long, deadline: Long, elapsed: Long, boot: Int) = writableDatabase.execSQL(
        "UPDATE session SET deadline=?, deadline_elapsed=?, boot=? WHERE id=?", arrayOf<Any>(deadline, elapsed, boot, id))

    // --- Alarm occurrences

    private fun occurrence(c: Cursor) = Occurrence(
        c.long("id"), c.longOrNull("session_id"), c.str("nudge_id"), c.str("branch")?.let(Branch::valueOf),
        AlarmSpec.from(JSONObject(c.str("spec")!!)), c.str("local")!!, c.long("fire_at"), c.str("last_date"),
        OccState.valueOf(c.str("state")!!), c.long("changed_at"),
    )
    fun occurrence(id: Long) = query("SELECT * FROM occurrence WHERE id=?", id, map = ::occurrence).firstOrNull()
    fun occurrences(vararg states: OccState) = query(
        "SELECT * FROM occurrence WHERE state IN (${states.joinToString { "'${it.name}'" }}) ORDER BY fire_at, id", map = ::occurrence)
    fun occurrencesOf(sessionId: Long) = query("SELECT * FROM occurrence WHERE session_id=? ORDER BY fire_at, id", sessionId, map = ::occurrence)

    fun add(o: Occurrence): Long = writableDatabase.insertOrThrow("occurrence", null, values(o))
    fun update(o: Occurrence) { writableDatabase.update("occurrence", values(o), "id=?", arrayOf("${o.id}")) }
    private fun values(o: Occurrence) = ContentValues().apply {
        put("session_id", o.sessionId); put("nudge_id", o.nudgeId); put("branch", o.branch?.name)
        put("spec", o.spec.toJson().toString()); put("local", o.local); put("fire_at", o.fireAt)
        put("last_date", o.lastDate); put("state", o.state.name); put("changed_at", o.changedAt)
    }
    fun deleteScheduled(nudgeId: String) { writableDatabase.delete("occurrence", "nudge_id=? AND state='SCHEDULED'", arrayOf(nudgeId)) }
    fun deleteOccurrence(id: Long) { writableDatabase.delete("occurrence", "id=?", arrayOf("$id")) }

    // --- Housekeeping and settings

    fun clearHistory() = tx {
        writableDatabase.execSQL("DELETE FROM session WHERE active=0 AND state<>'PENDING'")
        pruneOccurrences()
    }
    fun prune(keep: Int) = tx {
        writableDatabase.execSQL("DELETE FROM session WHERE active=0 AND state<>'PENDING' AND id <= (SELECT MAX(id) FROM session) - $keep")
        pruneOccurrences()
    }
    private fun pruneOccurrences() = writableDatabase.execSQL(
        "DELETE FROM occurrence WHERE state NOT IN ('SCHEDULED','SNOOZED','RINGING') AND (session_id IS NULL OR session_id NOT IN (SELECT id FROM session))")

    fun setting(key: String): String? = query("SELECT value FROM setting WHERE key=?", key) { it.getString(0) }.firstOrNull()
    fun setSetting(key: String, value: String) = writableDatabase.execSQL("INSERT OR REPLACE INTO setting VALUES(?,?)", arrayOf<Any>(key, value))
}
