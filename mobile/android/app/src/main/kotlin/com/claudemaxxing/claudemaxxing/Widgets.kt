package com.claudemaxxing.claudemaxxing

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.format.DateFormat
import android.util.Base64
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import androidx.annotation.RequiresApi
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Date

/**
 * The home screen widgets. lib/home_widgets.dart says what they show and this draws it as the app does (its Sessions
 * tab), in the phone's own palette: res/values-v31/widget_colors.xml, which the launcher resolves, so they follow the
 * wallpaper alone.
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

    /** The Dart side, in the app's engine or in one of its own; [other] answers what is not of the widgets' state. */
    fun channel(context: Context, engine: FlutterEngine, other: (MethodCall) -> Any?) =
        MethodChannel(engine.dartExecutor.binaryMessenger, "claudemaxxing/widgets").apply {
            setMethodCallHandler { call, result ->
                result.success(when (call.method) {
                    "save" -> { save(context, call.arguments as Map<*, *>); null }
                    "shown" -> prefs(context).getString("state", "")
                    else -> other(call)
                })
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
    fun percentText(window: String) = percent(window).let { if (it < 0) "–" else "$it\u00a0%" }
    /** With "2h 35m" kept on one line. */
    fun reset(window: String) = state?.optJSONObject(window)?.optString("reset").orEmpty().replace(Regex("(\\d[dh]) (?=\\d)"), "\$1\u00a0")
}

/** [layout] goes straight on the wallpaper, and [card] is it on a card, for a wallpaper too light for its text. */
abstract class MaxxWidget(private val layout: Int, private val card: Int) : AppWidgetProvider() {
    /** Fills [views]; false when there is nothing from a PC yet. */
    protected abstract fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean

    open fun show(context: Context, manager: AppWidgetManager, ids: IntArray) = manager.updateAppWidget(ids, views(context))

    protected fun views(context: Context, layout: Int = this.layout, card: Int = this.card): RemoteViews {
        var views = RemoteViews(context.packageName, layout)
        if (Build.VERSION.SDK_INT >= 29) views.setLightBackgroundLayoutId(card)
        if (!draw(context, views, Shown(context))) views = RemoteViews(context.packageName, R.layout.widget_empty)
        views.setOnClickPendingIntent(android.R.id.background, Widgets.open(context, ""))
        return views
    }

    protected fun header(context: Context, views: RemoteViews, shown: Shown, title: String) {
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_seen, if (shown.online) "${shown.state?.optString("pc")} · ${shown.seen}" else shown.seen)
        views.setInt(R.id.widget_link, "setColorFilter", context.getColor(if (shown.online) R.color.widget_ok else R.color.widget_error))
        views.setViewVisibility(R.id.widget_refresh, if (Widgets.busy) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.widget_busy, if (Widgets.busy) View.VISIBLE else View.GONE)
        views.setOnClickPendingIntent(R.id.widget_refresh, Widgets.arrow(context))
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        show(context, manager, ids)
        if (Widgets.due(context)) Widgets.refresh(context, goAsync())
    }
}

/** The week's ring, as a part of the session's beside it. */
private const val WEEK = 0.65f

/** The session's ring, in dp, in a widget of this size with the week's beside it (layout/widget_ring.xml, 54 of text). */
fun ringBeside(width: Float, height: Float, fontScale: Float) =
    minOf((width - 24) / (1 + WEEK), width - 88, height - 54 * fontScale).coerceAtLeast(40f)

/** The same with the week's under it (layout/widget_ring_tall.xml: 74 of its row and the margins, 40 of text). */
fun ringOver(width: Float, height: Float, fontScale: Float) = minOf(width - 16, height - 74 - 40 * fontScale)

class RingWidget : MaxxWidget(R.layout.widget_ring, R.layout.widget_ring_card) {
    override fun draw(context: Context, views: RemoteViews, shown: Shown): Boolean {
        if (shown.state == null) return false
        ring(views, R.id.widget_session_ring, shown.percent("session"))
        views.setTextViewText(R.id.widget_session_percent, shown.percentText("session"))
        views.setTextViewText(R.id.widget_session_reset, if (shown.online) shown.reset("session") else shown.seen)
        ring(views, R.id.widget_week_ring, shown.percent("week"))
        views.setTextViewText(R.id.widget_week_percent, shown.percentText("week"))
        views.setTextViewText(R.id.widget_week_reset, shown.reset("week"))
        return true
    }

    /** Drawn for each size the launcher gives it (upright, on its side); before Android 12, always side by side. */
    override fun show(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (Build.VERSION.SDK_INT < 31) return super.show(context, manager, ids)
        for (id in ids) {
            @Suppress("DEPRECATION")
            val sizes = manager.getAppWidgetOptions(id).getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES).orEmpty()
            manager.updateAppWidget(id, if (sizes.isEmpty()) views(context) else RemoteViews(sizes.associateWith { sized(context, it) }))
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = show(context, manager, intArrayOf(id))

    @RequiresApi(31)
    private fun sized(context: Context, size: SizeF): RemoteViews {
        val scale = context.resources.configuration.fontScale
        val beside = ringBeside(size.width, size.height, scale)
        val over = ringOver(size.width, size.height, scale)
        // Whichever leaves the session's ring larger.
        if (over > beside) return views(context, R.layout.widget_ring_tall, R.layout.widget_ring_tall_card).apply { size(R.id.widget_session_box, R.id.widget_session_percent, over) }
        return views(context).apply {
            size(R.id.widget_session_box, R.id.widget_session_percent, beside)
            size(R.id.widget_week_box, R.id.widget_week_percent, beside * WEEK)
            setViewLayoutWidth(R.id.widget_session_column, maxOf(96f, beside + 8), TypedValue.COMPLEX_UNIT_DIP)
            setViewLayoutWidth(R.id.widget_week_column, maxOf(72f, beside * WEEK + 8), TypedValue.COMPLEX_UNIT_DIP)
            if (beside < 120) return@apply
            for (label in listOf(R.id.widget_session_label, R.id.widget_week_label)) setTextViewTextSize(label, TypedValue.COMPLEX_UNIT_SP, 14f)
            for (reset in listOf(R.id.widget_session_reset, R.id.widget_week_reset)) setTextViewTextSize(reset, TypedValue.COMPLEX_UNIT_SP, 12f)
        }
    }

    @RequiresApi(31)
    private fun RemoteViews.size(box: Int, percent: Int, ring: Float) {
        setViewLayoutWidth(box, ring, TypedValue.COMPLEX_UNIT_DIP)
        setViewLayoutHeight(box, ring, TypedValue.COMPLEX_UNIT_DIP)
        setTextViewTextSize(percent, TypedValue.COMPLEX_UNIT_DIP, ring / 4)
    }

    /** From 90 % in the warning color, as the app's meter: the ring's secondary value (drawable/widget_ring.xml). */
    private fun ring(views: RemoteViews, id: Int, percent: Int) {
        views.setProgressBar(id, 100, if (percent < 90) maxOf(0, percent) else 0, false)
        views.setInt(id, "setSecondaryProgress", if (percent < 90) 0 else percent)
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

/** A session's symbol, as the PC draws it (EggFrames in lib/eggs.dart). */
private class Egg(private val json: JSONObject) {
    private val drawn = HashMap<String, Bitmap>()
    val still = draw(json.getString("still"))
    val interval = json.getInt("interval")

    /** Its frames working or speaking; none in any other state. */
    fun moving(state: String): List<Bitmap> {
        val frames = if (state == "thinking" || state == "speaking") json.getJSONArray(state) else return emptyList()
        return (0 until frames.length()).map { draw(frames.getString(it)) }
    }

    /** One bitmap for the frames that repeat: a widget's memory has a limit. */
    private fun draw(png: String) = drawn.getOrPut(png) { Base64.decode(png, Base64.DEFAULT).let { BitmapFactory.decodeByteArray(it, 0, it.size) } }
}

/** The rows of SessionsWidget: a list that scrolls, on every Android. */
class WidgetRows : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent) = object : RemoteViewsFactory {
        private var sessions = JSONArray()
        private var online = true
        private var icon = 0
        private val eggs = HashMap<String, Egg>()

        override fun onDataSetChanged() {
            val shown = Shown(this@WidgetRows)
            val state = shown.state
            online = shown.online
            sessions = state?.optJSONArray("sessions") ?: JSONArray()
            icon = resources.getIdentifier(state?.optString("icon").orEmpty(), "drawable", packageName)
        }

        override fun getViewAt(position: Int): RemoteViews {
            val row = RemoteViews(packageName, R.layout.widget_row)
            val session = sessions.optJSONObject(position) ?: return row
            val egg = egg(session.optString("egg"))
            // Without the PC nobody knows if it still works.
            val moving = if (online && egg != null) egg.moving(session.optString("state")) else emptyList()
            if (egg != null) row.setImageViewBitmap(R.id.widget_row_egg, egg.still)
            else row.setImageViewResource(R.id.widget_row_icon, if (icon != 0) icon else R.drawable.ic_launcher_monochrome)
            row.removeAllViews(R.id.widget_row_moving)
            for (frame in moving) row.addView(R.id.widget_row_moving, RemoteViews(packageName, R.layout.widget_frame).apply { setImageViewBitmap(R.id.widget_frame, frame) })
            row.setInt(R.id.widget_row_moving, "setFlipInterval", if (egg != null && moving.isNotEmpty()) egg.interval else 60_000)
            row.setViewVisibility(R.id.widget_row_moving, if (moving.isEmpty()) View.GONE else View.VISIBLE)
            row.setViewVisibility(R.id.widget_row_egg, if (egg != null && moving.isEmpty()) View.VISIBLE else View.GONE)
            row.setViewVisibility(R.id.widget_row_icon, if (egg != null) View.GONE else View.VISIBLE)
            row.setTextViewText(R.id.widget_row_name, session.optString("name"))
            row.setTextViewText(R.id.widget_row_role, session.optString("role"))
            // Without the PC, what it was doing is no news.
            val waits = session.optString("state") == "waiting"
            val says = waits || online
            row.setTextViewText(R.id.widget_row_state, if (says) session.optString("label") else "")
            row.setTextViewText(R.id.widget_row_folder, (if (says) " · " else "") + session.optString("folder"))
            val color = if (waits) R.color.widget_primary else if (session.optString("state") == "idle") R.color.widget_muted else R.color.widget_text
            // By its name where it can be: the launcher resolves it again when the wallpaper changes.
            if (Build.VERSION.SDK_INT >= 31) row.setColor(R.id.widget_row_state, "setTextColor", color)
            else row.setTextColor(R.id.widget_row_state, getColor(color))
            row.setViewVisibility(R.id.widget_row_waits, if (waits) View.VISIBLE else View.GONE)
            row.setOnClickFillInIntent(R.id.widget_row, Intent().putExtra(Widgets.OPEN, session.optString("id")))
            return row
        }

        /** The session's symbol in its color, from the ones the app keeps (EggCache in lib/eggs.dart); null until it has it. */
        private fun egg(file: String) = eggs[file] ?: try {
            Egg(JSONObject(File(cacheDir, file).readText())).also { eggs[file] = it }
        } catch (_: Exception) {
            null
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
