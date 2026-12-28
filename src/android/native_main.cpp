#include <sky/probe.hpp>
#include <sky/render.hpp>
#include <sky/types.hpp>
#include <sky/data.hpp>
#include <sky/archive_import.hpp>
#include <sky/zip_import.hpp>
#include <sky/runtime.hpp>
#include <sky/assets.hpp>

#include <android/configuration.h>
#include <android/input.h>
#include <android/log.h>
#include <android/looper.h>
#include <android/native_window.h>
#include <android_native_app_glue.h>
#include <jni.h>

#include <algorithm>
#include <array>
#include <optional>
#include <vector>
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
enum class Mode : int { Location=0, Terrain=1, Formats=2, Imported=3 };
std::atomic<int> mode_requested{-1};
// UI and input event coordinates are logical pixels, independent of the
// swapchain image/buffer dimensions used for Vulkan pre-rotation.
std::atomic<std::uint64_t> ui_extent{0};
std::atomic<int> ui_rotation{-1};
std::atomic<bool> viewport_changed{false};
std::mutex prepared_mutex;
std::optional<sky::probe::Report> prepared_import;
std::atomic<std::uint64_t> activity_generation{0};
std::mutex extraction_mutex;
std::mutex wake_mutex;
ALooper* native_looper = nullptr;

void wake_worker() {
    // A JNI request can arrive while a clean/idle scene is sleeping indefinitely.
    std::lock_guard lock(wake_mutex);
    if (native_looper) ALooper_wake(native_looper);
}
void request_reset() { reset_requested.store(true); wake_worker(); }
void request_mode(Mode mode) { mode_requested.store(static_cast<int>(mode)); wake_worker(); }
std::string safe_diagnostic(const std::string& value) {
    // Real Data reports may contain byte strings not valid in JNI modified UTF-8.
    std::string clean; clean.reserve(value.size());
    for (const unsigned char c:value) clean.push_back((c>=32&&c<=126)||c=='\n'||c=='\r'||c=='\t'?static_cast<char>(c):'?');
    return clean;
}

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
                const auto clean=safe_diagnostic(*value);
                jstring text = env->NewStringUTF(clean.c_str());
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
    sky::runtime::TerrainHeight height;
    std::optional<sky::Vec3> spawn;
    float spawn_yaw=0.f;
    std::uint64_t revision=0;
    bool prepared=false, valid=false;
};

struct State {
    android_app* app = nullptr;
    sky::render::Renderer renderer;
    Slot location, terrain, formats, imported;
    Mode mode=Mode::Location;
    std::uint64_t next_revision=4;
    sky::runtime::ThirdPersonState player;
    std::array<sky::SceneFrame,10> avatar_parts;
    bool avatar_ready=false;
    sky::render::DynamicMesh avatar;
    float pending_yaw=0.f, pending_pitch=0.f;
    Touch move, look, menu, pinch;
    sky::Vec3 orbit_target{}, default_target{}, bounds_lo{}, bounds_hi{};
    float span=1.0f, orbit_radius=1.0f, default_radius=1.0f;
    bool resumed = false, focused = false, redraw = false;
    bool fatal_draw = false;
    std::uint64_t presented = 0;
    std::string last_renderer_status;
    std::string last_surface_status;
    std::chrono::steady_clock::time_point last_status{};
    explicit State(android_app* owner) : app(owner) {}
    Slot& slot() {
        switch (mode) { case Mode::Location: return location; case Mode::Terrain: return terrain; case Mode::Formats: return formats; case Mode::Imported: return imported; }
        return formats;
    }
    bool third_person() const { return mode==Mode::Location; }
    bool survey() const { return mode==Mode::Terrain || mode==Mode::Imported; }
    const char* mode_name() const {
        switch (mode) { case Mode::Location:return "location"; case Mode::Terrain:return "terrain"; case Mode::Formats:return "formats"; case Mode::Imported:return "imported"; }
        return "formats";
    }
    sky::Camera& camera() { return slot().frame.camera; }
    bool available() { return slot().valid; }
    void status(std::string text) {
        if (text == last_renderer_status) return;
        last_renderer_status = std::move(text);
        __android_log_print(ANDROID_LOG_INFO, kLogTag, "%s", last_renderer_status.c_str());
        java_call(app, "updateRendererStatus", &last_renderer_status);
    }
    void clear_touches() { move.clear(); look.clear(); menu.clear(); pinch.clear(); pending_yaw=0; pending_pitch=0; }
    void orbit_position() {
        auto& c=camera();
        const float h=std::cos(c.pitch)*orbit_radius;
        c.position={orbit_target.x-h*std::sin(c.yaw), orbit_target.y-orbit_radius*std::sin(c.pitch),
                    orbit_target.z+h*std::cos(c.yaw)};
    }
    void setup_orbit() {
        if (!survey() || !available()) return;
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
        if (third_person() && available()) {
            try {
                player={};
                if (!slot().spawn || !slot().height || !sky::runtime::initialize_third_person(player,*slot().spawn,slot().spawn_yaw,slot().height)) {
                    slot().valid=false; slot().summary+="\nTechnical third-person spawn unavailable"; return;
                }
                camera()=player.camera;
                if (!avatar_ready) { avatar_parts=sky::assets::make_technical_avatar_parts(); avatar_ready=true; }
                if (!sky::runtime::build_third_person_proxy_mesh(player,avatar_parts,avatar.vertices,avatar.indices)) {
                    slot().valid=false; slot().summary+="\nSynthetic NIF mannequin assembly unavailable"; return;
                }
            } catch (const std::exception& e) { slot().valid=false; slot().summary+=std::string("\nTechnical third-person setup failed: ")+e.what(); }
        }
    }
    void populate_slot(Slot& selected,sky::probe::Report report,const char* label,bool require_all) {
        const auto passed=std::count_if(report.checks.begin(),report.checks.end(),[](auto& c){return c.ok;});
        selected.frame=std::move(report.frame);
        selected.reset_camera=selected.frame.camera;
        selected.height=std::move(report.terrain_height);
        selected.spawn=report.spawn_feet; selected.spawn_yaw=report.spawn_yaw;
        std::string reason;
        selected.valid=!selected.frame.vertices.empty()&&!selected.frame.indices.empty()&&sky::render::validate_scene(selected.frame,&reason);
        if (require_all && !report.ok()) { selected.valid=false; reason="A required technical check failed"; }
        selected.summary=std::string(label)+": "+std::to_string(passed)+"/"+std::to_string(report.checks.size())+
            " checks; "+std::to_string(selected.frame.indices.size()/3)+" tris; "+std::to_string(selected.frame.textures.size())+" decoded textures\n"+report.summary();
        if (!selected.valid) selected.summary += "\nRenderable imported geometry unavailable: "+reason;
        selected.prepared=true;
        selected.revision=++next_revision;
    }
    void announce_mode() {
        setup_orbit(); reset_view();
        // Imported game-data details remain in the local UI; avoid printing game names/assets to logcat.
        if (mode!=Mode::Imported) __android_log_print(ANDROID_LOG_INFO,kLogTag,"%s",slot().summary.c_str());
        const std::string label=mode_name();
        java_call(app,"updateProbeMode",&label);
        java_call(app,"updateProbeStatus",&slot().summary);
        presented=0; last_status={};
        if (renderer.ready()&&!fatal_draw) status(available()?"Vulkan ready; waiting for selected mode":"Vulkan ready; selected mode has no valid geometry");
    }
    void prepare_probe() {
        auto& selected=slot();
        if (!selected.prepared) {
            selected.prepared=true;
            try {
                const char* base=app->activity->internalDataPath;
                if (!base||!*base) throw std::runtime_error("Internal app data directory missing");
                const auto directory=std::filesystem::path(base)/(mode==Mode::Location?"synthetic_oblivion_location_m4":mode==Mode::Terrain?"synthetic_terrain_m2":"synthetic_probe");
                std::filesystem::create_directories(directory);
                auto report=mode==Mode::Location?sky::probe::run_oblivion_location_probe(directory):mode==Mode::Terrain?sky::probe::run_terrain_probe(directory):sky::probe::run_technical_probe(directory);
                populate_slot(selected,std::move(report),mode==Mode::Location?"TES IV technical location":mode==Mode::Terrain?"Terrain":"Formats",mode!=Mode::Formats);
            } catch (const std::exception& e) {
                selected.summary=std::string("Technical probe failed: ")+e.what(); selected.valid=false;
            } catch (...) { selected.summary="Technical probe failed (unknown error)"; selected.valid=false; }
        }
        announce_mode();
    }
    void show_imported() {
        std::optional<sky::probe::Report> pending;
        { std::lock_guard lock(prepared_mutex); pending=std::move(prepared_import); prepared_import.reset(); }
        if (!pending) return; // No successful explicit preparation; never relabel a fixture.
        Slot fresh;
        populate_slot(fresh,std::move(*pending),"Selected real game master CELL (partial import)",false);
        if (!fresh.valid) return;
        imported=std::move(fresh); mode=Mode::Imported; announce_mode();
    }
    void start_surface() {
        if (!app->window) return;
        renderer.shutdown();
        presented=0; last_status={}; fatal_draw=false; last_surface_status.clear();
        if (!renderer.initialize(static_cast<void*>(app->window))) {
            fatal_draw=true;
            status("Vulkan unavailable: "+renderer.last_error());
            return;
        }
        status(available()?"Vulkan initialized; waiting for first presentation":"Vulkan initialized; no valid imported mesh");
        surface_status();
        redraw=available();
    }
    void end_surface() {
        renderer.shutdown(); clear_touches(); redraw=false; presented=0; fatal_draw=false;
    }
    struct Extent { int width=0,height=0; };
    [[nodiscard]] Extent logical_ui_extent() const {
        const auto packed=ui_extent.load();
        const Extent posted{static_cast<int>(packed>>32),static_cast<int>(packed&0xffffffffu)};
        const Extent content{app->contentRect.right-app->contentRect.left,app->contentRect.bottom-app->contentRect.top};
        const int orientation=app->config?AConfiguration_getOrientation(app->config):ACONFIGURATION_ORIENTATION_ANY;
        auto plausible=[orientation](Extent e) {
            if(e.width<=0||e.height<=0) return false;
            if(orientation==ACONFIGURATION_ORIENTATION_LAND) return e.width>=e.height;
            if(orientation==ACONFIGURATION_ORIENTATION_PORT) return e.height>=e.width;
            return true;
        };
        if(plausible(posted)) return posted;
        if(plausible(content)) return content;
        Extent native{app->window?ANativeWindow_getWidth(app->window):0,app->window?ANativeWindow_getHeight(app->window):0};
        // A pre-rotated buffer can report a portrait extent while the Android
        // Activity is landscape. Input remains in Android logical coordinates.
        if(native.width>0&&native.height>0&&!plausible(native)) std::swap(native.width,native.height);
        if(plausible(native)) return native;
        return {std::max(1,native.width),std::max(1,native.height)};
    }
    [[nodiscard]] float screen_width() const { return static_cast<float>(logical_ui_extent().width); }
    void surface_status() {
        const auto ui=logical_ui_extent();
        const int w=app->window?ANativeWindow_getWidth(app->window):0;
        const int h=app->window?ANativeWindow_getHeight(app->window):0;
        const auto r=ui_rotation.load();
        const auto rot=(r>=0&&r<=3)?std::to_string(r*90):std::string("unknown");
        std::string s="Android UI "+std::to_string(ui.width)+"x"+std::to_string(ui.height)+"; native buffer "+std::to_string(w)+"x"+std::to_string(h)+"; display rotation "+rot+" deg; Vulkan "+renderer.surface_diagnostics();
        if(s==last_surface_status) return;
        last_surface_status=std::move(s);
        __android_log_print(ANDROID_LOG_INFO,kLogTag,"%s",last_surface_status.c_str());
        java_call(app,"updateSurfaceStatus",&last_surface_status);
    }
    [[nodiscard]] float density() const {
        if (!app->config) return 1;
        const int d=AConfiguration_getDensity(app->config);
        return d>=120&&d<=1000 ? static_cast<float>(d)/160.0f : 1.0f;
    }
    bool moving() const {
        if (move.id>=0 && std::hypot(move.x-move.origin_x,move.y-move.origin_y)>0.5f*density()) return true;
        if (!third_person() || !player.initialized) return false;
        // Finish deceleration, gait fade, and orbit smoothing after fingers lift.
        const float orbit_error=std::abs(std::remainder(player.target_yaw-player.orbit_yaw,kTau));
        const float pitch_error=std::abs(player.target_pitch-player.orbit_pitch);
        const float follow_error=std::hypot(player.feet.x-player.camera_focus.x,player.feet.z-player.camera_focus.z);
        return player.speed>.025f || std::hypot(player.velocity.x,player.velocity.z)>.025f || player.gait_weight>.015f ||
            player.run_weight>.015f || orbit_error>.003f || pitch_error>.003f || follow_error>.025f ||
            (!player.camera_obstructed && std::abs(player.camera_distance-4.2f)>.025f);
    }
    void move_camera(float dt) {
        if (third_person()) {
            sky::runtime::ThirdPersonInput input;
            const float length=90.f*density();
            if (move.id>=0) {
                input.move_x=std::clamp((move.x-move.origin_x)/length,-1.f,1.f);
                input.move_y=std::clamp((move.origin_y-move.y)/length,-1.f,1.f);
                input.run=std::hypot(input.move_x,input.move_y)>.55f;
            }
            input.look_yaw=std::exchange(pending_yaw,0.f);
            input.look_pitch=std::exchange(pending_pitch,0.f);
            if (!sky::runtime::update_third_person(player,input,dt,slot().height)) throw std::runtime_error("Technical third-person motion unavailable");
            camera()=player.camera;
            if (!sky::runtime::build_third_person_proxy_mesh(player,avatar_parts,avatar.vertices,avatar.indices)) throw std::runtime_error("Technical mannequin pose unavailable");
            return;
        }
        if (move.id<0) return;
        const float drag_span=90.0f*density();
        const float horizontal=std::clamp((move.x-move.origin_x)/drag_span,-1.0f,1.0f);
        const float forward=std::clamp((move.origin_y-move.y)/drag_span,-1.0f,1.0f);
        auto& c=camera();
        const float speed=survey()?std::clamp(orbit_radius*.45f,3.0f,std::max(3.0f,span*.65f)):2.0f;
        const float dx=speed*dt*(horizontal*std::cos(c.yaw)+forward*std::sin(c.yaw));
        const float dz=speed*dt*(horizontal*std::sin(c.yaw)-forward*std::cos(c.yaw));
        if (survey()) {
            orbit_target.x=std::clamp(orbit_target.x+dx,bounds_lo.x,bounds_hi.x);
            orbit_target.z=std::clamp(orbit_target.z+dz,bounds_lo.z,bounds_hi.z);
            orbit_position();
        } else { c.position.x+=dx; c.position.z+=dz; }
    }
    void draw(float dt) {
        if (!available() || !renderer.ready() || fatal_draw) return;
        move_camera(dt);
        redraw=false;
        const auto result=third_person()?renderer.draw_cached(slot().frame,slot().revision,avatar):renderer.draw_cached(slot().frame,slot().revision);
        using R=sky::render::DrawResult;
        switch (result) {
        case R::Presented: {
            const auto now=std::chrono::steady_clock::now();
            ++presented;
            surface_status();
            // Count successful presentations only; idle frames are intentionally skipped.
            if (presented==1 || now-last_status>=std::chrono::seconds(1) || (!moving()&&look.id<0&&pinch.id<0)) {
                last_status=now;
                status("Vulkan: "+std::to_string(presented)+" frame(s) presented / "+mode_name());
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
        state.clear_touches();
        if (state.renderer.ready()) state.renderer.notify_resize();
        state.redraw=true; break;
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
        else if (s.survey() && s.pinch.id<0 && x>=s.screen_width()*.5f) s.pinch.start(id,x,y);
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
                    const float dyaw=(x-s.look.x)*sensitivity,dpitch=-(y-s.look.y)*sensitivity;
                    if (s.third_person()) {
                        s.pending_yaw=std::clamp(s.pending_yaw+dyaw,-kTau,kTau);
                        s.pending_pitch=std::clamp(s.pending_pitch+dpitch,-1.5f,1.5f);
                    } else {
                        auto& c=s.camera();
                        c.yaw=std::remainder(c.yaw+dyaw,kTau);
                        c.pitch=s.survey()?std::clamp(c.pitch+dpitch,-1.42f,-.08f):std::clamp(c.pitch+dpitch,-1.4f,1.4f);
                        if (s.survey()) s.orbit_position();
                    }
                }
                s.look.x=x; s.look.y=y; s.redraw=true;
            } else if (id==s.pinch.id) { s.pinch.x=x; s.pinch.y=y; s.redraw=true; }
            else if (id==s.menu.id) { s.menu.x=x; s.menu.y=y; }
        }
        if (s.available() && s.survey() && s.look.id>=0 && s.pinch.id>=0) {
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
                if (relative<.25f) java_call(app,"showMainMenu");
                else if (relative<.5f) java_call(app,"showReportDialog");
                else if (relative<.75f) request_reset();
                else java_call(app,"selectGameArchive");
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
        auto p=sky::data::Plugin::open_fd(fd,"Selected.esm",limits);
        return std::string(p.header().format==sky::data::PluginFormat::Oblivion?"Oblivion (20-byte records)":"Skyrim-family (24-byte records)")+": "+std::to_string(p.records().size())+" indexed records / "+std::to_string(p.groups().size())+" groups";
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
// JNI return values have fixed fields, avoiding path/report delimiter ambiguity.
std::string utf8(JNIEnv* env,jstring input) {
    if (!input) throw std::runtime_error("Missing input");
    const char* text=env->GetStringUTFChars(input,nullptr);
    if (!text) throw std::runtime_error("String unavailable");
    std::string out(text); env->ReleaseStringUTFChars(input,text); return out;
}
jobjectArray strings(JNIEnv* env,const std::vector<std::string>& values) {
    jclass cls=env->FindClass("java/lang/String");
    if (!cls) return nullptr;
    jobjectArray arr=env->NewObjectArray(static_cast<jsize>(values.size()),cls,nullptr);
    env->DeleteLocalRef(cls);
    if (!arr) return nullptr;
    for (jsize i=0;i<static_cast<jsize>(values.size());++i) {
        const auto& value=values[static_cast<std::size_t>(i)];
        // Reports can contain original filenames from parsers. Modified UTF-8
        // must not receive arbitrary malformed byte strings; keep ASCII diagnostics.
        const std::string clean=safe_diagnostic(value);
        jstring j=env->NewStringUTF(clean.c_str());
        if (!j) return nullptr;
        env->SetObjectArrayElement(arr,i,j); env->DeleteLocalRef(j);
        if (env->ExceptionCheck()) return nullptr;
    }
    return arr;
}
} // namespace

extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeSetUiViewport(JNIEnv*,jclass,jint width,jint height,jint rotation) {
    if(width<=0||height<=0||width>65535||height>65535||rotation<0||rotation>3) return;
    const auto packed=(static_cast<std::uint64_t>(width)<<32)|static_cast<std::uint32_t>(height);
    const auto old_extent=ui_extent.exchange(packed);
    const auto old_rotation=ui_rotation.exchange(rotation);
    if(old_extent!=packed||old_rotation!=rotation) { viewport_changed.store(true); wake_worker(); }
}
extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeResetCamera(JNIEnv*,jclass) { request_reset(); }
extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeSelectMode(JNIEnv*,jclass,jint mode) {
    if (mode>=0&&mode<=2) request_mode(static_cast<Mode>(mode));
}
extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeDiscardPreparedData(JNIEnv*,jclass) { std::lock_guard lock(prepared_mutex); prepared_import.reset(); }
extern "C" JNIEXPORT void JNICALL
Java_org_skycompat_engine_SkyActivity_nativeShowImportedData(JNIEnv*,jclass) { request_mode(Mode::Imported); }
extern "C" JNIEXPORT jstring JNICALL
Java_org_skycompat_engine_SkyActivity_nativeIndexDocument(JNIEnv* env,jclass,jint fd,jboolean archive) {
    try { return env->NewStringUTF(index_document(fd,archive==JNI_TRUE).c_str()); }
    catch (...) { return env->NewStringUTF("Native metadata indexing failed"); }
}

extern "C" JNIEXPORT jobjectArray JNICALL
Java_org_skycompat_engine_SkyActivity_nativeImportGameArchive(JNIEnv* env,jobject activity,jint fd,jstring root) {
    std::unique_lock lock(extraction_mutex,std::try_to_lock);
    if (!lock.owns_lock()) return strings(env,{"error","","Another game archive import is running."});
    try {
        const auto path=utf8(env,root);
        jclass cls=env->GetObjectClass(activity);
        const auto progress=env->GetMethodID(cls,"onArchiveProgress","(JJII)Z");
        const auto cancelled=env->GetMethodID(cls,"isArchiveCancelled","()Z");
        env->DeleteLocalRef(cls);
        if (!progress||!cancelled||env->ExceptionCheck()) {
            env->ExceptionClear(); return strings(env,{"error","","Archive import UI callback unavailable."});
        }
        auto check_cancel=[&] {
            const auto v=env->CallBooleanMethod(activity,cancelled);
            if (env->ExceptionCheck()) { env->ExceptionClear(); return true; }
            return v==JNI_TRUE;
        };
        auto last=std::chrono::steady_clock::time_point{};
        bool callback_cancel=false;
        const auto report=sky::archiveimport::import_game_fd(fd,path,{},[&](const sky::zipimport::Progress& p){
            const auto now=std::chrono::steady_clock::now();
            if (p.bytes_done!=p.bytes_total && now-last<std::chrono::milliseconds(200)) return;
            last=now;
            const auto v=env->CallBooleanMethod(activity,progress,static_cast<jlong>(p.bytes_done),static_cast<jlong>(p.bytes_total),static_cast<jint>(p.files_done),static_cast<jint>(p.files_total));
            if (env->ExceptionCheck()) { env->ExceptionClear(); callback_cancel=true; }
            if (v!=JNI_TRUE) callback_cancel=true;
        },[&]{return callback_cancel||check_cancel();});
        const auto game=report.game==sky::zipimport::Game::oblivion?"Oblivion (classic TES IV)":"Skyrim-family TES V";
        return strings(env,{"ok",report.data_directory.string(),std::string("Detected master family: ")+game+"; master "+report.master_filename+". Committed "+std::to_string(report.extracted_files)+" Data files / "+std::to_string(report.extracted_bytes)+" bytes. Skipped "+std::to_string(report.skipped_files)+" non-imported files. No executable files launched. This is format recognition, not proof of game authenticity or full compatibility."});
    } catch (const std::exception& e) {
        return strings(env,{"error","",std::string("Game archive import refused: ")+e.what()});
    } catch (...) { return strings(env,{"error","","Game archive import failed."}); }
}
extern "C" JNIEXPORT jobjectArray JNICALL
Java_org_skycompat_engine_SkyActivity_nativePrepareImportedData(JNIEnv* env,jobject activity,jstring path) {
    const auto generation=activity_generation.load();
    { std::lock_guard lock(prepared_mutex); prepared_import.reset(); }
    try {
        jclass cls=env->GetObjectClass(activity);
        jmethodID callback=cls?env->GetMethodID(cls,"onPreviewPhase","(Ljava/lang/String;)V"):nullptr;
        if(cls)env->DeleteLocalRef(cls);
        if(env->ExceptionCheck())env->ExceptionClear();
        auto report=sky::probe::run_imported_cell_probe(utf8(env,path),[&](std::string_view phase){
            // Phase strings are developer-authored; never log source paths or file bytes.
            const auto text=safe_diagnostic(std::string(phase));
            __android_log_print(ANDROID_LOG_INFO,kLogTag,"Imported-cell phase: %s",text.c_str());
            if(!callback||activity_generation.load()!=generation)return;
            jstring message=env->NewStringUTF(text.c_str());
            if(message){env->CallVoidMethod(activity,callback,message);env->DeleteLocalRef(message);}
            if(env->ExceptionCheck())env->ExceptionClear();
        });
        std::string summary=report.summary();
        std::string why;
        const bool valid=!report.frame.vertices.empty()&&!report.frame.indices.empty()&&sky::render::validate_scene(report.frame,&why);
        if (!valid) summary+="\nNo renderable real CELL from supported data. No test fixture substituted. "+why;
        if (valid) {
            std::lock_guard lock(prepared_mutex);
            if (activity_generation.load()!=generation) return strings(env,{"error","Activity closed during preparation."});
            prepared_import=std::move(report);
        }
        return strings(env,{valid?"ready":"index",summary});
    } catch (const std::exception& e) { return strings(env,{"error",std::string("Real Data preview failed: ")+e.what()}); }
      catch (...) { return strings(env,{"error","Real Data preview failed."}); }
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
    ++activity_generation;
    state.prepare_probe();
    auto last=std::chrono::steady_clock::now();
    // The static landscape does not need continuous drawing when idle; camera
    // changes, lifecycle events, and transient Vulkan retries request frames.
    while (!app->destroyRequested) {
        const bool active=state.available()&&state.renderer.ready()&&!state.fatal_draw&&
                state.resumed&&state.focused&&(state.redraw||state.moving());
        const bool pending=mode_requested.load()>=0||reset_requested.load()||viewport_changed.load();
        int events=0;
        android_poll_source* source=nullptr;
        int result=ALooper_pollOnce(pending?0:active?12:-1,nullptr,&events,reinterpret_cast<void**>(&source));
        while (result>=0&&!app->destroyRequested) {
            if (source) source->process(app,source);
            source=nullptr;
            result=ALooper_pollOnce(0,nullptr,&events,reinterpret_cast<void**>(&source));
        }
        if (app->destroyRequested) break;
        if (viewport_changed.exchange(false)) {
            state.clear_touches();
            if(state.renderer.ready()) state.renderer.notify_resize();
            state.redraw=true;
        }
        int selected_mode=mode_requested.exchange(-1);
        if (selected_mode>=0&&selected_mode<=3) {
            try {
                if (selected_mode==3) state.show_imported();
                else { state.mode=static_cast<Mode>(selected_mode); state.prepare_probe(); }
                // An explicit switch may recover from a rejected/fatal earlier mode.
                if (state.fatal_draw && app->window) state.start_surface();
            } catch (const std::exception& e) { state.status(std::string("Mode preparation failed: ")+e.what()); }
            catch (...) { state.status("Mode preparation failed"); }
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
    ++activity_generation;
    { std::lock_guard lock(prepared_mutex); prepared_import.reset(); }
    state.end_surface(); app->userData=nullptr;
}
