#include <sky/probe.hpp>
#include <sky/render.hpp>
#include <sky/types.hpp>
#include <sky/data.hpp>

#include <android/configuration.h>
#include <android/input.h>
#include <android/log.h>
#include <android/looper.h>
#include <android/native_window.h>
#include <android_native_app_glue.h>
#include <jni.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <mutex>
#include <string>
#include <stdexcept>
#include <utility>

namespace {
constexpr char kLogTag[] = "SkyCompat";
constexpr float kTau = 6.28318530718f;
std::atomic<bool> reset_requested{false};
std::atomic<bool> toggle_requested{false};
std::mutex wake_mutex;
ALooper* native_looper = nullptr;

void wake_worker() {
    // A JNI request can arrive while a clean/idle scene is sleeping indefinitely.
    std::lock_guard lock(wake_mutex);
    if (native_looper) ALooper_wake(native_looper);
}
void request_reset() { reset_requested.store(true); wake_worker(); }
void request_toggle() { toggle_requested.store(true); wake_worker(); }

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
    } else if (state != JNI_OK) return;
    jclass klass = env->GetObjectClass(app->activity->clazz);
    if (klass) {
        jmethodID id = env->GetMethodID(klass, method, value ? "(Ljava/lang/String;)V" : "()V");
        if (id && !env->ExceptionCheck()) {
            if (value) {
                jstring text = env->NewStringUTF(value->c_str());
                if (text) {
                    env->CallVoidMethod(app->activity->clazz, id, text);
                    env->DeleteLocalRef(text);
                }
            } else env->CallVoidMethod(app->activity->clazz, id);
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
struct Slot {
    sky::SceneFrame frame;
    sky::Camera reset_camera;
    std::string summary;
    std::uint64_t revision=0;
    bool prepared=false, valid=false;
};

struct State {
    android_app* app = nullptr;
    sky::render::Renderer renderer;
    Slot terrain, formats;
    bool terrain_mode=true;
    Touch move, look, menu, pinch;
    sky::Vec3 orbit_target{}, default_target{}, bounds_lo{}, bounds_hi{};
    float span=1.0f, orbit_radius=1.0f, default_radius=1.0f;
    bool resumed = false, focused = false, redraw = false;
    bool fatal_draw = false;
    std::uint64_t presented = 0;
    std::string last_renderer_status;
    std::chrono::steady_clock::time_point last_status{};
    explicit State(android_app* owner) : app(owner) {}
    Slot& slot() { return terrain_mode ? terrain : formats; }
    sky::Camera& camera() { return slot().frame.camera; }
    bool available() { return slot().valid; }
    void status(std::string text) {
        if (text == last_renderer_status) return;
        last_renderer_status = std::move(text);
        __android_log_print(ANDROID_LOG_INFO, kLogTag, "%s", last_renderer_status.c_str());
        java_call(app, "updateRendererStatus", &last_renderer_status);
    }
    void clear_touches() { move.clear(); look.clear(); menu.clear(); pinch.clear(); }
    void orbit_position() {
        auto& c=camera();
        const float h=std::cos(c.pitch)*orbit_radius;
        c.position={orbit_target.x-h*std::sin(c.yaw), orbit_target.y-orbit_radius*std::sin(c.pitch),
                    orbit_target.z+h*std::cos(c.yaw)};
    }
    void setup_orbit() {
        if (!terrain_mode || !available()) return;
        auto& f=slot().frame;
        bounds_lo=bounds_hi=f.vertices.front().position;
        for (const auto& v:f.vertices) {
            bounds_lo.x=std::min(bounds_lo.x,v.position.x); bounds_lo.y=std::min(bounds_lo.y,v.position.y); bounds_lo.z=std::min(bounds_lo.z,v.position.z);
            bounds_hi.x=std::max(bounds_hi.x,v.position.x); bounds_hi.y=std::max(bounds_hi.y,v.position.y); bounds_hi.z=std::max(bounds_hi.z,v.position.z);
        }
        const sky::Vec3 center{(bounds_lo.x+bounds_hi.x)*.5f,(bounds_lo.y+bounds_hi.y)*.5f,(bounds_lo.z+bounds_hi.z)*.5f};
        span=std::max({1.f,bounds_hi.x-bounds_lo.x,bounds_hi.y-bounds_lo.y,bounds_hi.z-bounds_lo.z});
        const auto& c=slot().reset_camera;
        const sky::Vec3 forward{std::sin(c.yaw)*std::cos(c.pitch),std::sin(c.pitch),-std::cos(c.yaw)*std::cos(c.pitch)};
        default_radius=std::clamp((center.x-c.position.x)*forward.x+(center.y-c.position.y)*forward.y+(center.z-c.position.z)*forward.z,span*.08f,span*3.f);
        default_target={c.position.x+default_radius*forward.x,c.position.y+default_radius*forward.y,c.position.z+default_radius*forward.z};
        orbit_target=default_target; orbit_radius=default_radius;
    }
    void reset_view() {
        camera()=slot().reset_camera;
        orbit_target=default_target; orbit_radius=default_radius;
        clear_touches(); redraw=true;
    }
    void prepare_probe() {
        auto& selected=slot();
        if (!selected.prepared) {
            selected.prepared=true;
            selected.revision=terrain_mode ? 2 : 1;
            std::string summary;
            try {
                const char* base = app->activity->internalDataPath;
                if (!base || !*base) throw std::runtime_error("Internal app data directory missing");
                // Synthetic fixtures only, in app-private storage. SAF selection is
                // never implicitly converted to a filesystem pathname.
                const auto directory = std::filesystem::path(base) / (terrain_mode ? "synthetic_terrain_m2" : "synthetic_probe");
                std::filesystem::create_directories(directory);
                auto report = terrain_mode ? sky::probe::run_terrain_probe(directory) : sky::probe::run_technical_probe(directory);
                const auto passed=std::count_if(report.checks.begin(),report.checks.end(),[](auto& c){return c.ok;});
                selected.frame=std::move(report.frame);
                selected.reset_camera=selected.frame.camera;
                std::string reason;
                selected.valid=!selected.frame.vertices.empty()&&!selected.frame.indices.empty()&&sky::render::validate_scene(selected.frame,&reason);
                if (terrain_mode && !report.ok()) { selected.valid=false; reason="A required terrain check failed"; }
                const auto cell_check=std::find_if(report.checks.begin(),report.checks.end(),[](auto& c){return c.ok&&c.name=="M2 streamed CELL/LAND";});
                const auto cells=cell_check!=report.checks.end()?cell_check->detail.substr(0,cell_check->detail.find(','))+"; ":std::string{};
                const auto counts=cells+std::to_string(selected.frame.indices.size()/3)+" tris";
                summary=std::string(terrain_mode?"Terrain: ":"Formats: ")+std::to_string(passed)+"/"+std::to_string(report.checks.size())+
                    " checks; "+counts+"; "+std::to_string(selected.frame.textures.size())+" decoded textures\n"+report.summary();
                if (!selected.valid) summary += "\nTechnical import mesh unavailable: " + reason;
            } catch (const std::exception& e) {
                summary = std::string("Technical probe failed: ") + e.what();
                selected.valid = false;
            } catch (...) {
                summary = "Technical probe failed (unknown error)";
                selected.valid = false;
            }
            selected.summary=std::move(summary);
        }
        setup_orbit(); reset_view();
        __android_log_print(ANDROID_LOG_INFO, kLogTag, "%s", selected.summary.c_str());
        const std::string mode=terrain_mode?"terrain":"formats";
        java_call(app, "updateProbeMode", &mode);
        java_call(app, "updateProbeStatus", &selected.summary);
        presented=0;
        last_status={};
        if (renderer.ready() && !fatal_draw) {
            status(available()?"Vulkan ready; waiting for selected probe presentation":"Vulkan ready; selected probe has no valid imported mesh");
        }
    }
    void start_surface() {
        if (!app->window) return;
        renderer.shutdown();
        presented=0; last_status={}; fatal_draw=false;
        if (!renderer.initialize(static_cast<void*>(app->window))) {
            fatal_draw=true;
            status("Vulkan unavailable: "+renderer.last_error());
            return;
        }
        status(available()?"Vulkan initialized; waiting for first presentation":"Vulkan initialized; no valid imported mesh");
        redraw=available();
    }
    void end_surface() {
        renderer.shutdown(); clear_touches(); redraw=false; presented=0; fatal_draw=false;
    }
    [[nodiscard]] float screen_width() const {
        return app->window ? static_cast<float>(std::max(1, ANativeWindow_getWidth(app->window))) : 1.0f;
    }
    [[nodiscard]] float density() const {
        if (!app->config) return 1;
        const int d=AConfiguration_getDensity(app->config);
        return d>=120&&d<=1000 ? static_cast<float>(d)/160.0f : 1.0f;
    }
    bool moving() const { return move.id>=0 && std::hypot(move.x-move.origin_x,move.y-move.origin_y)>0.5f*density(); }
    void move_camera(float dt) {
        if (move.id<0) return;
        const float drag_span=90.0f*density();
        const float horizontal=std::clamp((move.x-move.origin_x)/drag_span,-1.0f,1.0f);
        const float forward=std::clamp((move.origin_y-move.y)/drag_span,-1.0f,1.0f);
        auto& c=camera();
        const float speed=terrain_mode?std::clamp(orbit_radius*.45f,3.0f,std::max(3.0f,span*.65f)):2.0f;
        const float dx=speed*dt*(horizontal*std::cos(c.yaw)+forward*std::sin(c.yaw));
        const float dz=speed*dt*(horizontal*std::sin(c.yaw)-forward*std::cos(c.yaw));
        if (terrain_mode) {
            orbit_target.x=std::clamp(orbit_target.x+dx,bounds_lo.x,bounds_hi.x);
            orbit_target.z=std::clamp(orbit_target.z+dz,bounds_lo.z,bounds_hi.z);
            orbit_position();
        } else { c.position.x+=dx; c.position.z+=dz; }
    }
    void draw(float dt) {
        if (!available() || !renderer.ready() || fatal_draw) return;
        move_camera(dt);
        redraw=false;
        const auto result=renderer.draw_cached(slot().frame,slot().revision);
        using R=sky::render::DrawResult;
        switch (result) {
        case R::Presented: {
            const auto now=std::chrono::steady_clock::now();
            ++presented;
            // Count successful presentations only; idle frames are intentionally skipped.
            if (presented==1 || now-last_status>=std::chrono::seconds(1) || (move.id<0&&look.id<0&&pinch.id<0)) {
                last_status=now;
                status("Vulkan: "+std::to_string(presented)+" frame(s) presented / "+(terrain_mode?"terrain probe":"format probe"));
            }
            break;
        }
        case R::Retry: redraw=true; break; // No success claim until Presented.
        case R::SurfaceLost:
            status("Vulkan surface lost; waiting for a new native window"); renderer.shutdown(); fatal_draw=true; break;
        case R::InvalidFrame:
            status("Vulkan test frame rejected: "+renderer.last_error()); fatal_draw=true; break;
        case R::Fatal:
            status("Vulkan rendering failed: "+renderer.last_error()); renderer.shutdown(); fatal_draw=true; break;
        }
    }
};

void command(android_app* app, int32_t cmd) {
    auto& state=*static_cast<State*>(app->userData);
    switch (cmd) {
    case APP_CMD_INIT_WINDOW: state.start_surface(); break;
    case APP_CMD_TERM_WINDOW: state.end_surface(); break;
    case APP_CMD_WINDOW_RESIZED:
    case APP_CMD_CONFIG_CHANGED:
    case APP_CMD_CONTENT_RECT_CHANGED:
    case APP_CMD_WINDOW_REDRAW_NEEDED:
        if (state.renderer.ready()) state.renderer.notify_resize();
        state.redraw=true; break;
    case APP_CMD_RESUME: state.resumed=true; state.redraw=true; break;
    case APP_CMD_PAUSE:
    case APP_CMD_STOP: state.resumed=false; state.clear_touches(); break;
    case APP_CMD_GAINED_FOCUS: state.focused=true; state.redraw=true; break;
    case APP_CMD_LOST_FOCUS: state.focused=false; state.clear_touches(); break;
    case APP_CMD_DESTROY: state.end_surface(); break;
    default: break;
    }
}

int32_t input(android_app* app, AInputEvent* event) {
    if (AInputEvent_getType(event)!=AINPUT_EVENT_TYPE_MOTION) return 0;
    const int source=AInputEvent_getSource(event);
    if ((source&AINPUT_SOURCE_TOUCHSCREEN)!=AINPUT_SOURCE_TOUCHSCREEN) return 0;
    auto& s=*static_cast<State*>(app->userData);
    const int action=AMotionEvent_getAction(event);
    const int kind=action&AMOTION_EVENT_ACTION_MASK;
    const int idx=(action&AMOTION_EVENT_ACTION_POINTER_INDEX_MASK)>>AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT;
    const auto count=AMotionEvent_getPointerCount(event);
    if (kind==AMOTION_EVENT_ACTION_CANCEL) { s.clear_touches(); return 1; }
    if (kind==AMOTION_EVENT_ACTION_DOWN || kind==AMOTION_EVENT_ACTION_POINTER_DOWN) {
        if (idx<0 || static_cast<size_t>(idx)>=count) return 0;
        const int id=AMotionEvent_getPointerId(event,idx);
        const float x=AMotionEvent_getX(event,idx),y=AMotionEvent_getY(event,idx);
        if (kind==AMOTION_EVENT_ACTION_DOWN) s.clear_touches();
        // Header fallback is available even if a device fails to composite the Java popup.
        if (y<58.0f*s.density() && s.menu.id<0) s.menu.start(id,x,y);
        else if (x<s.screen_width()*.5f && s.move.id<0) s.move.start(id,x,y);
        else if (s.look.id<0) s.look.start(id,x,y);
        else if (s.terrain_mode && s.pinch.id<0 && x>=s.screen_width()*.5f) s.pinch.start(id,x,y);
        return 1;
    }
    if (kind==AMOTION_EVENT_ACTION_MOVE) {
        const float sensitivity=.0035f/s.density();
        const float old_distance=std::hypot(s.look.x-s.pinch.x,s.look.y-s.pinch.y);
        for (size_t i=0;i<count;++i) {
            const int id=AMotionEvent_getPointerId(event,i);
            const float x=AMotionEvent_getX(event,i),y=AMotionEvent_getY(event,i);
            if (id==s.move.id) { s.move.x=x; s.move.y=y; s.redraw=true; }
            else if (id==s.look.id) {
                if (s.available() && s.pinch.id<0) {
                    auto& c=s.camera();
                    c.yaw=std::remainder(c.yaw+(x-s.look.x)*sensitivity,kTau);
                    c.pitch=s.terrain_mode?std::clamp(c.pitch-(y-s.look.y)*sensitivity,-1.42f,-.08f):std::clamp(c.pitch-(y-s.look.y)*sensitivity,-1.4f,1.4f);
                    if (s.terrain_mode) s.orbit_position();
                }
                s.look.x=x; s.look.y=y; s.redraw=true;
            } else if (id==s.pinch.id) { s.pinch.x=x; s.pinch.y=y; s.redraw=true; }
            else if (id==s.menu.id) { s.menu.x=x; s.menu.y=y; }
        }
        if (s.available() && s.terrain_mode && s.look.id>=0 && s.pinch.id>=0) {
            const float next_distance=std::hypot(s.look.x-s.pinch.x,s.look.y-s.pinch.y);
            if (old_distance>6.f*s.density() && next_distance>6.f*s.density()) {
                s.orbit_radius=std::clamp(s.orbit_radius*old_distance/next_distance,s.span*.1f,s.span*3.f);
                s.orbit_position();
            }
        }
        return 1;
    }
    if (kind==AMOTION_EVENT_ACTION_UP || kind==AMOTION_EVENT_ACTION_POINTER_UP) {
        if (idx<0 || static_cast<size_t>(idx)>=count) return 0;
        const int id=AMotionEvent_getPointerId(event,idx);
        if (id==s.move.id) { s.move.clear(); s.redraw=true; }
        if (id==s.look.id) { s.look.clear(); s.pinch.clear(); s.redraw=true; }
        if (id==s.pinch.id) { s.pinch.clear(); s.redraw=true; }
        if (id==s.menu.id) {
            const float x=AMotionEvent_getX(event,idx),y=AMotionEvent_getY(event,idx);
            const float distance=std::hypot(x-s.menu.origin_x,y-s.menu.origin_y);
            if (distance<18.f*s.density() && y<72.f*s.density()) {
                const float relative=s.menu.origin_x/s.screen_width();
                if (relative<.25f) java_call(app,"showReportDialog");
                else if (relative<.5f) request_toggle();
                else if (relative<.75f) request_reset();
                else java_call(app,"selectDataDirectory");
            }
            s.menu.clear();
        }
        if (kind==AMOTION_EVENT_ACTION_UP) s.clear_touches();
        return 1;
    }
    return 0;
}

// The Java picker lends one explicit document FD to the C++ format loader.
// This indexes metadata; it never constructs a game, copies or extracts files.
std::string index_document(int fd,bool archive) {
    if (fd<0) return "Descriptor unavailable";
    sky::data::Limits limits;
    limits.max_records=1'500'000;
    limits.max_groups=250'000;
    limits.max_archive_entries=500'000;
    limits.max_archive_folders=100'000;
    limits.max_record_bytes=8u*1024u*1024u;
    limits.max_metadata_bytes=96ull*1024*1024;
    try {
        if (archive) {
            auto b=sky::data::BsaArchive::open_fd(fd,"Selected.bsa",limits);
            return "BSA v"+std::to_string(b.header().version)+": "+std::to_string(b.entries().size())+" indexed entries";
        }
        auto p=sky::data::Plugin::open_fd(fd,"Skyrim.esm",limits);
        return "TES4 plugin: "+std::to_string(p.records().size())+" indexed records / "+std::to_string(p.groups().size())+" groups";
    } catch (const sky::data::DataError& error) {
        using E=sky::data::ErrorCode;
        const char* reason="index failed";
        switch (error.code()) {
        case E::io: reason="descriptor/seek read unavailable"; break;
        case E::truncated: reason="truncated data"; break;
        case E::malformed: reason="malformed or unsupported format layout"; break;
        case E::unsupported: reason="unsupported format/provider descriptor"; break;
        case E::limit: reason="Android metadata budget exceeded"; break;
        case E::missing: reason="required metadata missing"; break;
        case E::changed: reason="source changed during indexing"; break;
        }
        // Do not expose record names, paths, or arbitrary contents in UI/logcat.
        return std::string(archive?"BSA refused: ":"Plugin refused: ")+reason;
    } catch (const std::bad_alloc&) {
        return "Metadata allocation unavailable";
    }
}
} // namespace

extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeResetCamera(JNIEnv*,jclass) { request_reset(); }
extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeToggleProbe(JNIEnv*,jclass) { request_toggle(); }
extern "C" JNIEXPORT jstring JNICALL
Java_org_skycompat_engine_SkyActivity_nativeIndexDocument(JNIEnv* env,jclass,jint fd,jboolean archive) {
    try { return env->NewStringUTF(index_document(fd,archive==JNI_TRUE).c_str()); }
    catch (...) { return env->NewStringUTF("Native metadata indexing failed"); }
}

extern "C" void android_main(android_app* app) {
    State state(app);
    app->userData=&state;
    app->onAppCmd=command;
    app->onInputEvent=input;
    {
        std::lock_guard lock(wake_mutex);
        native_looper=app->looper;
    }
    state.prepare_probe();
    auto last=std::chrono::steady_clock::now();
    // The static landscape does not need continuous drawing when idle; camera
    // changes, lifecycle events, and transient Vulkan retries request frames.
    while (!app->destroyRequested) {
        const bool active=state.available()&&state.renderer.ready()&&!state.fatal_draw&&
                state.resumed&&state.focused&&(state.redraw||state.moving());
        const bool pending=toggle_requested.load()||reset_requested.load();
        int events=0;
        android_poll_source* source=nullptr;
        int result=ALooper_pollOnce(pending?0:active?12:-1,nullptr,&events,reinterpret_cast<void**>(&source));
        while (result>=0&&!app->destroyRequested) {
            if (source) source->process(app,source);
            source=nullptr;
            result=ALooper_pollOnce(0,nullptr,&events,reinterpret_cast<void**>(&source));
        }
        if (app->destroyRequested) break;
        if (toggle_requested.exchange(false)) {
            state.terrain_mode=!state.terrain_mode;
            state.prepare_probe();
            // An explicit switch may recover from a rejected/fatal earlier mode.
            if (state.fatal_draw && app->window) state.start_surface();
        }
        if (reset_requested.exchange(false)) state.reset_view();
        const auto now=std::chrono::steady_clock::now();
        const float dt=std::clamp(std::chrono::duration<float>(now-last).count(),0.f,.05f);
        last=now;
        if (state.available()&&state.renderer.ready()&&!state.fatal_draw&&state.resumed&&state.focused&&(state.redraw||state.moving())) {
            try { state.draw(dt); }
            catch (const std::exception& error) { state.status(std::string("Native frame failed: ")+error.what()); state.renderer.shutdown(); state.fatal_draw=true; }
            catch (...) { state.status("Native frame failed (unknown error)"); state.renderer.shutdown(); state.fatal_draw=true; }
        }
    }
    {
        std::lock_guard lock(wake_mutex);
        if (native_looper==app->looper) native_looper=nullptr;
    }
    state.end_surface(); app->userData=nullptr;
}
