package android.view
import android.content.Context
import android.graphics.Canvas
import android.util.AttributeSet
class MotionEvent(val actionMasked: Int, val x: Float, val y: Float) {
    companion object { const val ACTION_DOWN = 0; const val ACTION_UP = 1; const val ACTION_MOVE = 2; const val ACTION_CANCEL = 3 }
}
open class View(val context: Context) {
    constructor(context: Context, attrs: AttributeSet) : this(context)
    constructor(context: Context, attrs: AttributeSet, defStyle: Int) : this(context)
    var width = 300
    var height = 300
    open fun onDraw(canvas: Canvas) {}
    open fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {}
    fun setMeasuredDimension(w: Int, h: Int) { width = w; height = h }
    open fun onTouchEvent(event: MotionEvent): Boolean = false
    fun invalidate() {}
}
