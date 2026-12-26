import android.content.Context
import android.view.MotionEvent
import android.view.MotionEvent.Companion.ACTION_CANCEL
import android.view.MotionEvent.Companion.ACTION_DOWN
import android.view.MotionEvent.Companion.ACTION_MOVE
import android.view.MotionEvent.Companion.ACTION_UP
import org.libsdl.app.SDLControllerManager as SDL
import ui.controls.JoystickLeft
import kotlin.math.abs

fun main() {
    val joystick = JoystickLeft(Context()).apply { setStick(0) }
    fun send(action: Int, x: Float, y: Float) {
        check(joystick.onTouchEvent(MotionEvent(action, x, y))) { "gesture was not consumed" }
    }
    fun axes(x: Float, y: Float, label: String) {
        val actualX = SDL.axes[0]
        val actualY = SDL.axes[1]
        check(actualX != null && actualY != null && abs(actualX - x) < .001f && abs(actualY - y) < .001f) {
            "$label: expected axes ($x,$y), got ($actualX,$actualY)"
        }
    }
    send(ACTION_DOWN, 120f, 130f)
    axes(0f, 0f, "landing is neutral")
    send(ACTION_MOVE, 190f, 130f)
    axes(.9f, 0f, "right move")
    send(ACTION_CANCEL, 190f, 130f)
    axes(0f, 0f, "interrupted move") // fails on tag 0.52.0-1 unpatched
    send(ACTION_DOWN, 30f, 40f)
    axes(0f, 0f, "next gesture starts at rest")
    send(ACTION_MOVE, 30f, 180f)
    axes(0f, 1f, "down saturates")
    send(ACTION_UP, 30f, 180f)
    axes(0f, 0f, "regular release")
    joystick.fixedCenter = true
    send(ACTION_DOWN, 70f, 150f)
    axes(-1f, 0f, "fixed stick starts relative to centre")
    send(ACTION_CANCEL, 70f, 150f)
    axes(0f, 0f, "fixed stick cancellation")
    check(SDL.registrations == 1)
    check(SDL.events.size == 16)
    println("PASS: floating and fixed stick; 8 synthetic events → 16 recorded SDL axis calls, one virtual device registration.")
}
