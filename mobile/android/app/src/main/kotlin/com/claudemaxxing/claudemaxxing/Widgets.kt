package com.claudemaxxing.claudemaxxing

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import android.widget.Toast
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Date

/**
 * The home screen widgets. lib/home_widgets.dart says what they show and this draws it, in the phone's own palette:
 * res/values*-v31/widget_colors.xml, which the launcher resolves, so they follow the wallpaper and the dark theme alone.
 */
object Widgets {
    const val OPEN = "open"
    const val ACTION = "action"
    private const val EVERY = 20 * 60_000L // under the half hour of updatePeriodMillis: one widget asks for all of them
    private const val GIVE_UP = 30_000L // Android ends a broadcast at 60 s
    private val fed = listOf(PlanWidget(), RingWidget(), SessionsWidget(), SaidWidget(), MusicWidget())
    private val main = Handler(Looper.getMainLooper())
    private var running = 0
    val busy get() = running > 0

    fun prefs(context: Context) = context.getSharedPreferences("widgets", Context.MODE_PRIVATE)!!

    /** The Dart side, in the app's engine or in one of its own; [other] answers what is not "save". */
    fun channel(context: Context, engine: FlutterEngine, other: (MethodCall) -> Any?) =
        MethodChannel(engine.dartExecutor.binaryMessenger, "claudemaxxing/widgets").apply {
            setMethodCallHandler { call, result ->
                result.success(if (call.method == "save") save(context, call.arguments as Map<*, *>) else other(call))
            }
        }

    /** Keeps and draws what changed, and the hour of the last news. True with the music widget on the home screen. */
    private fun save(context: Context, parts: Map<*, *>): Boolean {
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val online = parts["online"] == true
        val texts = parts.filterValues { it is String }
        if (texts.any { (key, text) -> prefs.getString("$key", "") != text } || online != prefs.getBoolean("online", true) ||
            online && now / 60_000 != prefs.getLong("at", 0) / 60_000) {
            val edit = prefs.edit().putBoolean("online", online)
            for ((key, text) in texts) edit.putString("$key", text as String)
            if (online) edit.putLong("at", now)
            edit.apply()
            redraw(context)
        }
        return ids(context, MusicWidget::class.java).isNotEmpty()
    }

    private fun ids(context: Context, widget: Class<*>) =
        AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, widget))

    private fun redraw(context: Context) {
        for (widget in fed) {
            val ids = ids(context, widget.javaClass)
            if (ids.isNotEmpty()) widget.show(context, AppWidgetManager.getInstance(context), ids)
        }
    }

    /** With the app running its poll feeds them. */
    fun due(context: Context) =
        MainActivity.widgets == null && System.currentTimeMillis() - prefs(context).getLong("tried", 0) > EVERY

    /** [action] on the PC, or "" for news of it: through the app if it runs, else with an engine only for this. */
    fun act(receiver: Context, action: String, broadcast: BroadcastReceiver.PendingResult) {
        if (busy && action.isEmpty()) return broadcast.finish()
        val context = receiver.applicationContext
        var engine: FlutterEngine? = null
        var over = false
        running++
        prefs(context).edit().putLong("tried", System.currentTimeMillis()).apply()
        redraw(context)
        fun end(message: String) {
            if (over) return
            over = true
            running--
            redraw(context)
            if (message.isNotEmpty()) Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
            engine?.destroy()
            broadcast.finish()
        }
        main.postDelayed({ end("") }, GIVE_UP)
        val app = MainActivity.widgets
        if (app != null) {
            return app.invokeMethod("act", action, object : MethodChannel.Result {
                override fun success(result: Any?) = end(result as? String ?: "")
                override fun error(code: String, message: String?, details: Any?) = end("")
                override fun notImplemented() = end("") // no PC paired: the app is on its welcome page
            })
        }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationComplete(context, null)
        val alone = FlutterEngine(context)
        engine = alone
        channel(context, alone) { call ->
            // After this answer: the engine can't go in the middle of its own call.
            if (call.method == "done") main.post { end(call.arguments as? String ?: "") }
            null
        }
        alone.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "widgetMain"), listOf(action))
    }

    /** Opens the app at [what] (_openFromWidget in lib/home.dart), or just opens it with "". Null: each row of a list says. */
    fun open(context: Context, what: String?): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (what != null) intent.putExtra(OPEN, what)
        val change = if (what != null) PendingIntent.FLAG_IMMUTABLE else if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getActivity(context, what?.hashCode() ?: 1, intent, PendingIntent.FLAG_UPDATE_CURRENT or change)
    }

    fun press(context: Context, action: String): PendingIntent = PendingIntent.getBroadcast(context, action.hashCode(),
        Intent(context, WidgetAction::class.java).putExtra(ACTION, action), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    /** As the headphones' press and hold. */
    fun talk(context: Context): PendingIntent = PendingIntent.getActivity(context, 0,
        Intent(context, VoiceActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
}

/** What lib/home_widgets.dart last saved. */
class Shown(context: Context) {
    private val prefs = Widgets.prefs(context)
    val state = part("state")
    val song = part("song")
    val said = part("said")
    val online = prefs.getBoolean("online", true)
    /** When the PC last answered, and that it doesn't now. */
    val seen: String = DateFormat.getTimeFormat(context).format(Date(prefs.getLong("at", 0)))
        .let { if (online) it else context.getString(R.string.widget_offline, it) }

    private fun part(name: String) = prefs.getString(name, "").orEmpty().let { if (it.isEmpty()) null else JSONObject(it) }

    fun percent(window: String) = state?.optJSONObject(window)?.optInt("percent", -1) ?: -1
    fun percentText(window: String) = percent(window).let { if (it < 0) "–" else "$it%" }
    fun reset(window: String) = state?.optJSONObject(window)?.optString("reset").orEmpty()
}

abstract class MaxxWidget(private val layout: Int) : AppWidgetProvider() {
    /** Fills [views]; false when there is nothing from a PC yet. */
    protected abstract fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean

    open fun show(context: Context, manager: AppWidgetManager, ids: IntArray) {
        var views = RemoteViews(context.packageName, layout)
        views.setOnClickPendingIntent(android.R.id.background, Widgets.open(context, ""))
        if (!draw(context, views, Shown(context))) {
            views = RemoteViews(context.packageName, R.layout.widget_empty)
            views.setOnClickPendingIntent(android.R.id.background, Widgets.open(context, ""))
        }
        manager.updateAppWidget(ids, views)
    }

    protected fun header(context: Context, views: RemoteViews, shown: Shown, title: String) {
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_seen, shown.seen)
        views.setViewVisibility(R.id.widget_refresh, if (Widgets.busy) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.widget_busy, if (Widgets.busy) View.VISIBLE else View.GONE)
        views.setOnClickPendingIntent(R.id.widget_refresh, Widgets.press(context, ""))
    }

    // The first of its kind on the home screen: it may need what no other one asked for.
    override fun onEnabled(context: Context) = Widgets.prefs(context).edit().remove("tried").apply()

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        show(context, manager, ids)
        if (Widgets.due(context)) Widgets.act(context, "", goAsync())
    }
}

class PlanWidget : MaxxWidget(R.layout.widget_plan) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        val state = shown.state ?: return false
        header(context, views, shown, state.optString("pc"))
        views.setTextViewText(R.id.widget_session_percent, shown.percentText("session"))
        views.setTextViewText(R.id.widget_session_reset, shown.reset("session"))
        views.setProgressBar(R.id.widget_session_bar, 100, maxOf(0, shown.percent("session")), false)
        views.setTextViewText(R.id.widget_week_percent, shown.percentText("week"))
        views.setTextViewText(R.id.widget_week_reset, shown.reset("week"))
        views.setProgressBar(R.id.widget_week_bar, 100, maxOf(0, shown.percent("week")), false)
        return true
    }
}

class RingWidget : MaxxWidget(R.layout.widget_ring) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        if (shown.state == null) return false
        views.setProgressBar(R.id.widget_ring, 100, maxOf(0, shown.percent("session")), false)
        views.setTextViewText(R.id.widget_session_percent, shown.percentText("session"))
        views.setTextViewText(R.id.widget_session_reset, if (shown.online) shown.reset("session") else shown.seen)
        return true
    }
}

class SessionsWidget : MaxxWidget(R.layout.widget_sessions) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        if (shown.state == null) return false
        header(context, views, shown, context.getString(R.string.widget_sessions))
        views.setRemoteAdapter(R.id.widget_rows, Intent(context, WidgetRows::class.java))
        views.setEmptyView(R.id.widget_rows, R.id.widget_none)
        views.setPendingIntentTemplate(R.id.widget_rows, Widgets.open(context, null))
        return true
    }

    override fun show(context: Context, manager: AppWidgetManager, ids: IntArray) {
        super.show(context, manager, ids)
        manager.notifyAppWidgetViewDataChanged(ids, R.id.widget_rows)
    }
}

/** The rows of SessionsWidget: a list that scrolls, on every Android. */
class WidgetRows : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent) = object : RemoteViewsFactory {
        private var sessions = JSONArray()
        private var icon = 0

        override fun onDataSetChanged() {
            val state = Shown(this@WidgetRows).state
            sessions = state?.optJSONArray("sessions") ?: JSONArray()
            icon = resources.getIdentifier(state?.optString("icon").orEmpty(), "drawable", packageName)
        }

        override fun getViewAt(position: Int): RemoteViews {
            val row = RemoteViews(packageName, R.layout.widget_row)
            val session = sessions.optJSONObject(position) ?: return row
            row.setImageViewResource(R.id.widget_row_icon, if (icon != 0) icon else R.drawable.ic_launcher_monochrome)
            row.setTextViewText(R.id.widget_row_name, session.optString("name"))
            row.setTextViewText(R.id.widget_row_folder, session.optString("folder"))
            row.setTextViewText(R.id.widget_row_state, session.optString("label"))
            row.setInt(R.id.widget_row_state, "setBackgroundResource", when (session.optString("state")) {
                "thinking" -> R.drawable.widget_chip_thinking
                "speaking" -> R.drawable.widget_chip_speaking
                else -> 0
            })
            row.setOnClickFillInIntent(R.id.widget_row, Intent().putExtra(Widgets.OPEN, session.optString("id")))
            return row
        }

        override fun onCreate() {}
        override fun onDestroy() {}
        override fun getCount() = sessions.length()
        override fun getLoadingView(): RemoteViews? = null
        override fun getViewTypeCount() = 1
        override fun getItemId(position: Int) = position.toLong()
        override fun hasStableIds() = false
    }
}

class SaidWidget : MaxxWidget(R.layout.widget_said) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        if (shown.state == null) return false
        val said = shown.said
        views.setTextViewText(R.id.widget_title, said?.optString("name") ?: context.getString(R.string.widget_said))
        views.setTextViewText(R.id.widget_seen, said?.optString("time").orEmpty())
        views.setTextViewText(R.id.widget_said_text, said?.optString("text") ?: context.getString(R.string.widget_said_none))
        if (said != null) views.setOnClickPendingIntent(android.R.id.background, Widgets.open(context, said.optString("session")))
        return true
    }
}

class MusicWidget : MaxxWidget(R.layout.widget_music) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        val pc = shown.state?.optString("pc") ?: return false
        val song = shown.song
        views.setTextViewText(R.id.widget_title, song?.optString("title").orEmpty().ifEmpty { context.getString(R.string.widget_no_song) })
        views.setTextViewText(R.id.widget_music_by, if (shown.online) song?.optString("by").orEmpty().ifEmpty { pc } else shown.seen)
        views.setImageViewResource(R.id.widget_play, if (song?.optBoolean("playing") == true) R.drawable.widget_ic_pause else R.drawable.widget_ic_play)
        views.setImageViewResource(R.id.widget_mute, if (song?.optBoolean("muted") == true) R.drawable.widget_ic_volume_off else R.drawable.widget_ic_volume_up)
        views.setOnClickPendingIntent(R.id.widget_play, Widgets.press(context, "media-play"))
        views.setOnClickPendingIntent(R.id.widget_next, Widgets.press(context, "media-next"))
        views.setOnClickPendingIntent(R.id.widget_previous, Widgets.press(context, "media-prev"))
        views.setOnClickPendingIntent(R.id.widget_mute, Widgets.press(context, "pc-mute"))
        return true
    }
}

class ActionsWidget : MaxxWidget(R.layout.widget_actions) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        views.setOnClickPendingIntent(R.id.widget_talk, Widgets.talk(context))
        views.setOnClickPendingIntent(R.id.widget_new, Widgets.open(context, "new"))
        views.setOnClickPendingIntent(R.id.widget_listen, Widgets.open(context, "listen"))
        views.setOnClickPendingIntent(R.id.widget_dark, Widgets.press(context, "dark"))
        return true
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = show(context, manager, ids)
}

class TalkWidget : MaxxWidget(R.layout.widget_talk) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        views.setOnClickPendingIntent(android.R.id.background, Widgets.talk(context))
        return true
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = show(context, manager, ids)
}

/** A widget's button. */
class WidgetAction : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) =
        Widgets.act(context, intent.getStringExtra(Widgets.ACTION).orEmpty(), goAsync())
}
