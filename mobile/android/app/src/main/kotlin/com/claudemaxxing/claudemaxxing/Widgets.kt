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
 * res/values-v31/widget_colors.xml, which the launcher resolves, so they follow the wallpaper alone.
 */
object Widgets {
    const val OPEN = "open"
    private const val EVERY = 20 * 60_000L // under the half hour of updatePeriodMillis: one widget asks for all of them
    private const val GIVE_UP = 30_000L // Android ends a broadcast at 60 s
    private val fed = listOf(RingWidget(), SessionsWidget())
    private val main = Handler(Looper.getMainLooper())
    var busy = false
        private set

    fun prefs(context: Context) = context.getSharedPreferences("widgets", Context.MODE_PRIVATE)!!

    /** The Dart side, in the app's engine or in one of its own; [other] answers what is not "save". */
    fun channel(context: Context, engine: FlutterEngine, other: (MethodCall) -> Any?) =
        MethodChannel(engine.dartExecutor.binaryMessenger, "claudemaxxing/widgets").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "save") save(context, call.arguments as Map<*, *>)
                result.success(if (call.method == "save") null else other(call))
            }
        }

    /** Keeps and draws what changed, and the hour of the last news. */
    private fun save(context: Context, parts: Map<*, *>) {
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val online = parts["online"] == true
        val state = parts["state"] as String? ?: prefs.getString("state", "")
        if (state != prefs.getString("state", "") || online != prefs.getBoolean("online", true) ||
            online && now / 60_000 != prefs.getLong("at", 0) / 60_000) {
            val edit = prefs.edit().putBoolean("online", online).putString("state", state)
            if (online) edit.putLong("at", now)
            edit.apply()
            redraw(context)
        }
    }

    private fun redraw(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (widget in fed) {
            val ids = manager.getAppWidgetIds(ComponentName(context, widget.javaClass))
            if (ids.isNotEmpty()) widget.show(context, manager, ids)
        }
    }

    /** By the hour of the last news: the app's poll feeds them, but Android freezes it in the background. */
    fun due(context: Context): Boolean {
        val prefs = prefs(context)
        return System.currentTimeMillis() - maxOf(prefs.getLong("tried", 0), prefs.getLong("at", 0)) > EVERY
    }

    /** Asks the PC for news: through the app if it runs, else with an engine only for this. */
    fun refresh(receiver: Context, broadcast: BroadcastReceiver.PendingResult) {
        if (busy) return broadcast.finish()
        val context = receiver.applicationContext
        var engine: FlutterEngine? = null
        busy = true
        prefs(context).edit().putLong("tried", System.currentTimeMillis()).apply()
        redraw(context)
        var over = false
        fun end() {
            if (over) return
            over = true
            busy = false
            redraw(context)
            engine?.destroy()
            broadcast.finish()
        }
        main.postDelayed({ end() }, GIVE_UP)
        val app = MainActivity.widgets
        if (app != null) {
            return app.invokeMethod("refresh", null, object : MethodChannel.Result {
                override fun success(result: Any?) = end()
                override fun error(code: String, message: String?, details: Any?) = end()
                override fun notImplemented() = end() // no PC paired: the app is on its welcome page
            })
        }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationComplete(context, null)
        val alone = FlutterEngine(context)
        engine = alone
        channel(context, alone) { call ->
            // After this answer: the engine can't go in the middle of its own call.
            if (call.method == "done") main.post { end() }
            null
        }
        alone.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "widgetMain"))
    }

    /** Opens the app at the session [what] (_openFromWidget in lib/home.dart), or just opens it with "". Null: each row of a list says. */
    fun open(context: Context, what: String?): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (what != null) intent.putExtra(OPEN, what)
        val change = if (what != null) PendingIntent.FLAG_IMMUTABLE else if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getActivity(context, what?.hashCode() ?: 1, intent, PendingIntent.FLAG_UPDATE_CURRENT or change)
    }

    fun arrow(context: Context): PendingIntent =
        PendingIntent.getBroadcast(context, 0, Intent(context, WidgetRefresh::class.java), PendingIntent.FLAG_IMMUTABLE)
}

/** What lib/home_widgets.dart last saved. */
class Shown(context: Context) {
    private val prefs = Widgets.prefs(context)
    val state = prefs.getString("state", "").orEmpty().let { if (it.isEmpty()) null else JSONObject(it) }
    val online = prefs.getBoolean("online", true)
    /** When the PC last answered, and that it doesn't now. */
    val seen: String = DateFormat.getTimeFormat(context).format(Date(prefs.getLong("at", 0)))
        .let { if (online) it else context.getString(R.string.widget_offline, it) }

    fun percent(window: String) = state?.optJSONObject(window)?.optInt("percent", -1) ?: -1
    fun percentText(window: String) = percent(window).let { if (it < 0) "–" else "$it%" }
    /** With "2h 35m" kept on one line. */
    fun reset(window: String) = state?.optJSONObject(window)?.optString("reset").orEmpty().replace(Regex("(\\d[dh]) (?=\\d)"), "\$1\u00a0")
}

/** [layout] goes straight on the wallpaper, and [card] is it on a card, for a wallpaper too light for its text. */
abstract class MaxxWidget(private val layout: Int, private val card: Int) : AppWidgetProvider() {
    /** Fills [views]; false when there is nothing from a PC yet. */
    protected abstract fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean

    open fun show(context: Context, manager: AppWidgetManager, ids: IntArray) {
        var views = RemoteViews(context.packageName, layout)
        if (Build.VERSION.SDK_INT >= 29) views.setLightBackgroundLayoutId(card)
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
        views.setOnClickPendingIntent(R.id.widget_refresh, Widgets.arrow(context))
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        show(context, manager, ids)
        if (Widgets.due(context)) Widgets.refresh(context, goAsync())
    }
}

class RingWidget : MaxxWidget(R.layout.widget_ring, R.layout.widget_ring_card) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        if (shown.state == null) return false
        views.setProgressBar(R.id.widget_session_ring, 100, maxOf(0, shown.percent("session")), false)
        views.setTextViewText(R.id.widget_session_percent, shown.percentText("session"))
        views.setTextViewText(R.id.widget_session_reset, if (shown.online) shown.reset("session") else shown.seen)
        views.setProgressBar(R.id.widget_week_ring, 100, maxOf(0, shown.percent("week")), false)
        views.setTextViewText(R.id.widget_week_percent, shown.percentText("week"))
        views.setTextViewText(R.id.widget_week_reset, shown.reset("week"))
        return true
    }
}

class SessionsWidget : MaxxWidget(R.layout.widget_sessions, R.layout.widget_sessions_card) {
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

/** The arrow of SessionsWidget. */
class WidgetRefresh : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Widgets.refresh(context, goAsync())
}
