package org.libsdl.app
object SDLControllerManager {
    val axes = mutableMapOf<Int, Float>()
    val events = mutableListOf<Pair<Int, Float>>()
    var registrations = 0
    fun nativeAddJoystick(id: Int, name: String, desc: String, vendor: Int, product: Int, acc: Boolean, buttons: Int, axes: Int, hats: Int, balls: Int) { registrations++ }
    fun onNativeJoy(id: Int, axis: Int, value: Float) { axes[axis] = value; events += axis to value }
}
