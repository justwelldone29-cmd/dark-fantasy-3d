package android.util
interface AttributeSet
class DisplayMetrics
object TypedValue {
    const val COMPLEX_UNIT_DIP = 1
    fun applyDimension(unit: Int, value: Float, metrics: DisplayMetrics): Float = value
}
