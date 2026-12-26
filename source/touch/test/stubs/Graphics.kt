package android.graphics
class Canvas { fun drawCircle(x: Float, y: Float, radius: Float, paint: Paint) {} }
object Color { const val GRAY = 0xff888888.toInt() }
class Paint {
    enum class Style { STROKE }
    var style = Style.STROKE
    var strokeWidth = 0f
    var color = 0
}
