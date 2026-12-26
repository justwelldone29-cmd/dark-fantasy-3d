package androidx.core.math
object MathUtils { fun clamp(value: Float, low: Float, high: Float): Float = value.coerceIn(low, high) }
