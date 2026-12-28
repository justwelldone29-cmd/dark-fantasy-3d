#include <sky/probe.hpp>
#include <sky/render.hpp>
#include <sky/types.hpp>

#include <android/configuration.h>
#include <android/input.h>
#include <android/log.h>
#include <android/native_window.h>
#include <android_native_app_glue.h>
#include <jni.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <string>
#include <stdexcept>
#include <utility>

namespace {
constexpr char kLogTag[] = "SkyCompat";
std::atomic<bool> reset_requested{false};

// NativeActivity's app_glue worker is not the Java UI thread. Always attach
// through JavaVM and use only the global activity object provided by the NDK.
void java_call(android_app* app, const char* method, const std::string* value = nullptr) {
    if (!app || !app->activity || !app->activity->vm || !app->activity->clazz) return;
    auto* vm = app->activity->vm;
    JNIEnv* env = nullptr;
    bool attached = false;
    const jint state = vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
    if (state == JNI_EDETACHED) {
        if (vm->AttachCurrentThread(&env, nullptr) != JNI_OK) return;
        attached = true;
    } else if (state != JNI_OK) {
        return;
    }
    jclass klass = env->GetObjectClass(app->activity->clazz);
    if (klass) {
        jmethodID id = env->GetMethodID(klass, method, value ? "(Ljava/lang/String;)V" : "()V");
        if (id && !env->ExceptionCheck()) {
            if (value) {
                // The probe/UI messages are developer-authored ASCII/UTF-8 diagnostics.
                jstring text = env->NewStringUTF(value->c_str());
                if (text) {
                    env->CallVoidMethod(app->activity->clazz, id, text);
                    env->DeleteLocalRef(text);
                }
            } else {
                env->CallVoidMethod(app->activity->clazz, id);
            }
        }
        env->DeleteLocalRef(klass);
    }
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        __android_log_print(ANDROID_LOG_WARN, kLogTag, "Java UI callback failed: %s", method);
    }
    if (attached) vm->DetachCurrentThread();
}

struct Touch {
    int id = -1;
    float origin_x = 0.0f, origin_y = 0.0f;
    float x = 0.0f, y = 0.0f;
    void start(int pointer, float px, float py) { id = pointer; origin_x = x = px; origin_y = y = py; }
    void clear() { id = -1; }
};

struct State {
    android_app* app = nullptr;
    sky::render::Renderer renderer;
    sky::SceneFrame frame;
    sky::Camera reset_camera;
    Touch move, look, menu;
    bool resumed = false;
    bool focused = false;
    bool redraw = false;
    bool first_presentation = false;
    bool fatal_draw = false;
    bool frame_available = false;
    std::string last_renderer_status;
    explicit State(android_app* owner) : app(owner) {}

    void status(std::string text) {
        if (text == last_renderer_status) return;
        last_renderer_status = std::move(text);
        __android_log_print(ANDROID_LOG_INFO, kLogTag, "%s", last_renderer_status.c_str());
        java_call(app, "updateRendererStatus", &last_renderer_status);
    }
    void clear_touches() { move.clear(); look.clear(); menu.clear(); }
    void prepare_probe() {
        std::string summary;
        try {
            const char* base = app->activity->internalDataPath;
            if (!base || !*base) throw std::runtime_error("Internal app data directory missing");
            // Synthetic fixtures only, in app-private storage. SAF selection is
            // never implicitly converted to a filesystem pathname.
            const auto directory = std::filesystem::path(base) / "synthetic_probe";
            std::filesystem::create_directories(directory);
            auto report = sky::probe::run_technical_probe(directory);
            summary = report.summary();
            frame = std::move(report.frame);
            reset_camera = frame.camera;
            std::string reason;
            frame_available = !frame.vertices.empty() && !frame.indices.empty() &&
                    sky::render::validate_scene(frame, &reason);
            if (!frame_available) summary += "\nTechnical import mesh unavailable: " + reason;
        } catch (const std::exception& e) {
            summary = std::string("Technical probe failed: ") + e.what();
            frame_available = false;
        } catch (...) {
            summary = "Technical probe failed (unknown error)";
            frame_available = false;
        }
        __android_log_print(ANDROID_LOG_INFO, kLogTag, "%s", summary.c_str());
        java_call(app, "updateProbeStatus", &summary);
    }
    void start_surface() {
        if (!app->window) return;
        renderer.shutdown();
        first_presentation = false;
        fatal_draw = false;
        if (!renderer.initialize(static_cast<void*>(app->window))) {
            fatal_draw = true;
            status("Vulkan unavailable: " + renderer.last_error());
            return;
        }
        status(frame_available ? "Vulkan initialized; waiting for first presentation" :
                "Vulkan initialized; no valid imported test mesh to present");
        redraw = frame_available;
    }
    void end_surface() {
        renderer.shutdown();
        clear_touches();
        redraw = false;
        first_presentation = false;
        fatal_draw = false;
    }
    [[nodiscard]] float screen_width() const {
        return app->window ? static_cast<float>(std::max(1, ANativeWindow_getWidth(app->window))) : 1.0f;
    }
    [[nodiscard]] float density() const {
        if (!app->config) return 1;
        const int d = AConfiguration_getDensity(app->config);
        // ACONFIGURATION_DENSITY_NONE/ANY do not correspond to dp scaling.
        return d >= 120 && d <= 1000 ? static_cast<float>(d) / 160.0f : 1.0f;
    }
    void move_camera(float delta_seconds) {
        if (reset_requested.exchange(false)) {
            frame.camera = reset_camera;
            clear_touches();
        }
        if (move.id < 0) return;
        const float span = 90.0f * density();
        const float horizontal = std::clamp((move.x - move.origin_x) / span, -1.0f, 1.0f);
        const float forward = std::clamp((move.origin_y - move.y) / span, -1.0f, 1.0f);
        constexpr float speed = 2.0f;
        frame.camera.position.x += speed * delta_seconds * (horizontal * std::cos(frame.camera.yaw) + forward * std::sin(frame.camera.yaw));
        frame.camera.position.z += speed * delta_seconds * (horizontal * std::sin(frame.camera.yaw) - forward * std::cos(frame.camera.yaw));
    }
    void draw(float delta_seconds) {
        if (!frame_available || !renderer.ready() || fatal_draw) return;
        move_camera(delta_seconds);
        redraw = false;
        const auto result = renderer.draw(frame);
        using R = sky::render::DrawResult;
        switch (result) {
        case R::Presented:
            if (!first_presentation) {
                first_presentation = true;
                status("Vulkan frame presented — synthetic imported mesh only");
            }
            break;
        case R::Retry:
            // Retried on the next active iteration; no success claim yet.
            break;
        case R::SurfaceLost:
            status("Vulkan surface lost; waiting for a new native window");
            renderer.shutdown();
            fatal_draw = true;
            break;
        case R::InvalidFrame:
            status("Vulkan test frame rejected: " + renderer.last_error());
            fatal_draw = true;
            break;
        case R::Fatal:
            status("Vulkan rendering failed: " + renderer.last_error());
            renderer.shutdown();
            fatal_draw = true;
            break;
        }
    }
};

void command(android_app* app, int32_t cmd) {
    auto& state = *static_cast<State*>(app->userData);
    switch (cmd) {
    case APP_CMD_INIT_WINDOW:
        state.start_surface();
        break;
    case APP_CMD_TERM_WINDOW:
        state.end_surface();
        break;
    case APP_CMD_WINDOW_RESIZED:
    case APP_CMD_CONFIG_CHANGED:
    case APP_CMD_CONTENT_RECT_CHANGED:
        if (state.renderer.ready()) state.renderer.notify_resize();
        state.redraw = true;
        break;
    case APP_CMD_WINDOW_REDRAW_NEEDED:
        if (state.renderer.ready()) state.renderer.notify_resize();
        state.redraw = true;
        break;
    case APP_CMD_RESUME:
        state.resumed = true;
        break;
    case APP_CMD_PAUSE:
    case APP_CMD_STOP:
        state.resumed = false;
        state.clear_touches();
        break;
    case APP_CMD_GAINED_FOCUS:
        state.focused = true;
        state.redraw = true;
        break;
    case APP_CMD_LOST_FOCUS:
        state.focused = false;
        state.clear_touches();
        break;
    case APP_CMD_DESTROY:
        state.end_surface();
        break;
    default: break;
    }
}

int32_t input(android_app* app, AInputEvent* event) {
    if (AInputEvent_getType(event) != AINPUT_EVENT_TYPE_MOTION) return 0;
    const int source = AInputEvent_getSource(event);
    if ((source & AINPUT_SOURCE_TOUCHSCREEN) != AINPUT_SOURCE_TOUCHSCREEN) return 0;
    auto& state = *static_cast<State*>(app->userData);
    const int action = AMotionEvent_getAction(event);
    const int kind = action & AMOTION_EVENT_ACTION_MASK;
    const int idx = (action & AMOTION_EVENT_ACTION_POINTER_INDEX_MASK) >> AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT;
    const auto count = AMotionEvent_getPointerCount(event);
    if (kind == AMOTION_EVENT_ACTION_CANCEL) { state.clear_touches(); return 1; }
    if (kind == AMOTION_EVENT_ACTION_DOWN || kind == AMOTION_EVENT_ACTION_POINTER_DOWN) {
        if (idx < 0 || static_cast<size_t>(idx) >= count) return 0;
        const int id = AMotionEvent_getPointerId(event, idx);
        const float x = AMotionEvent_getX(event, idx), y = AMotionEvent_getY(event, idx);
        if (kind == AMOTION_EVENT_ACTION_DOWN) state.clear_touches();
        // Header fallback: native input may receive the Java overlay's top-row taps.
        if (y < 58.0f * state.density() && state.menu.id < 0) state.menu.start(id, x, y);
        else if (x < state.screen_width() * 0.5f && state.move.id < 0) state.move.start(id, x, y);
        else if (state.look.id < 0) state.look.start(id, x, y);
        return 1;
    }
    if (kind == AMOTION_EVENT_ACTION_MOVE) {
        const float sensitivity = 0.0035f / state.density();
        for (size_t i = 0; i < count; ++i) {
            const int id = AMotionEvent_getPointerId(event, i);
            const float x = AMotionEvent_getX(event, i), y = AMotionEvent_getY(event, i);
            if (id == state.move.id) { state.move.x = x; state.move.y = y; }
            else if (id == state.look.id) {
                state.frame.camera.yaw = std::remainder(state.frame.camera.yaw + (x-state.look.x)*sensitivity, 6.28318530718f);
                state.frame.camera.pitch = std::clamp(state.frame.camera.pitch - (y-state.look.y)*sensitivity, -1.4f, 1.4f);
                state.look.x = x; state.look.y = y;
            } else if (id == state.menu.id) { state.menu.x = x; state.menu.y = y; }
        }
        return 1;
    }
    if (kind == AMOTION_EVENT_ACTION_UP || kind == AMOTION_EVENT_ACTION_POINTER_UP) {
        if (idx < 0 || static_cast<size_t>(idx) >= count) return 0;
        const int id = AMotionEvent_getPointerId(event, idx);
        if (id == state.move.id) state.move.clear();
        if (id == state.look.id) state.look.clear();
        if (id == state.menu.id) {
            const float x = AMotionEvent_getX(event, idx), y = AMotionEvent_getY(event, idx);
            const float distance = std::hypot(x-state.menu.origin_x, y-state.menu.origin_y);
            if (distance < 18.0f * state.density() && y < 72.0f*state.density()) {
                const float relative = state.menu.origin_x / state.screen_width();
                if (relative < 1.0f/3.0f) java_call(app, "showReportDialog");
                else if (relative < 2.0f/3.0f) reset_requested.store(true);
                else java_call(app, "selectDataDirectory");
            }
            state.menu.clear();
        }
        if (kind == AMOTION_EVENT_ACTION_UP) state.clear_touches();
        return 1;
    }
    return 0;
}
} // namespace

extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeResetCamera(JNIEnv*, jclass) {
    reset_requested.store(true);
}

extern "C" void android_main(android_app* app) {
    State state(app);
    app->userData = &state;
    app->onAppCmd = command;
    app->onInputEvent = input;
    state.prepare_probe();
    auto last = std::chrono::steady_clock::now();
    // Native Vulkan and all app_glue lifecycle events stay on this worker thread.
    while (!app->destroyRequested) {
        const bool active = state.frame_available && state.renderer.ready() && !state.fatal_draw &&
                ((state.resumed && state.focused) || state.redraw);
        int events = 0;
        android_poll_source* source = nullptr;
        int result = ALooper_pollOnce(active ? 12 : -1, nullptr, &events,
                reinterpret_cast<void**>(&source));
        while (result >= 0 && !app->destroyRequested) {
            if (source) source->process(app, source);
            source = nullptr;
            result = ALooper_pollOnce(0, nullptr, &events, reinterpret_cast<void**>(&source));
        }
        if (app->destroyRequested) break;
        const auto now = std::chrono::steady_clock::now();
        const float dt = std::clamp(std::chrono::duration<float>(now-last).count(), 0.0f, 0.05f);
        last = now;
        if (state.renderer.ready() && !state.fatal_draw && ((state.resumed && state.focused) || state.redraw)) {
            try {
                state.draw(dt);
            } catch (const std::exception& error) {
                state.status(std::string("Native frame failed: ") + error.what());
                state.renderer.shutdown();
                state.fatal_draw = true;
            } catch (...) {
                state.status("Native frame failed (unknown error)");
                state.renderer.shutdown();
                state.fatal_draw = true;
            }
        }
    }
    state.end_surface();
    app->userData = nullptr;
}
