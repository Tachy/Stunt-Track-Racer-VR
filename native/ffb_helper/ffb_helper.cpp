// Force feedback helper for Stunt Track Racer VR (Windows, DirectInput 8).
//
// Godot reads the wheel through SDL but has no force feedback API beyond
// rumble, so the game starts this small program and drives it over stdin.
//
//   ffb_helper.exe --vid <n> --pid <n> [--name "<joypad name>"] [--probe] [--test]
//
// The device is the attached force feedback game controller whose USB
// vendor / product id (or, without ids, whose name) matches the joypad the
// game uses. No match: "NODEVICE" and exit - wheels without a motor (e.g. the
// Thrustmaster T80) are simply left alone.
//
// stdin, one command per line (forces are -1..1, + pushes the rim to the right):
//   F <constant> <spring> <damper> <rumble> <rumble_hz> <engine> <engine_hz>
//     constant   constant force on the rim
//     spring     centring spring strength 0..1 (centre = straight wheel)
//     damper     damper strength 0..1
//     rumble     sine vibration amplitude 0..1, at rumble_hz (the road)
//     engine     a second one, at engine_hz (the engine)
//   Q            stop all forces and exit
// stdout: "READY <device name>", "NODEVICE", "ERROR <stage> <hresult>", "BYE".
//
// Safety: no command for WATCHDOG_MS -> all forces off (game hangs); stdin
// closed (game quit or crashed) -> forces off and exit.
//
// --probe: report the matched device and exit. --test: run a short force
// sequence without the game (spring, push right, push left, rumble) and
// print the measured wheel motion, used to check the force direction.

#define DIRECTINPUT_VERSION 0x0800
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dinput.h>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>

#pragma comment(lib, "dinput8.lib")
#pragma comment(lib, "dxguid.lib")
#pragma comment(lib, "user32.lib")

static const DWORD WATCHDOG_MS = 300;
// The engine's revs change all the time: its effect is sent again at most this
// often, so that the steering force never waits behind it.
static const DWORD ENGINE_MS = 25;
// DirectInput constant force sign: a positive magnitude turns the rim to the
// left (measured with --test on a Logitech G923), the protocol uses + = right.
static const LONG FORCE_SIGN = -1;

struct Params {
    float constant = 0.0f;
    float spring = 0.0f;
    float damper = 0.0f;
    float rumble = 0.0f;
    float rumble_hz = 20.0f;
    float engine = 0.0f;
    float engine_hz = 50.0f;
};

static std::mutex g_mutex;
static Params g_params;
static DWORD g_last_cmd = 0;
static std::atomic<bool> g_quit{false};

static LPDIRECTINPUT8 g_di = nullptr;
static LPDIRECTINPUTDEVICE8 g_dev = nullptr;
static std::wstring g_dev_name;
static DWORD g_axis_ofs = DIJOFS_X;

struct Match {
    unsigned vid = 0, pid = 0;
    std::wstring name;
    GUID guid{};
    bool found = false;
    std::wstring found_name;
};

static std::wstring lower(std::wstring s) {
    for (auto &c : s) c = (wchar_t)towlower(c);
    return s;
}

static BOOL CALLBACK enum_devices(const DIDEVICEINSTANCEW *inst, VOID *ctx) {
    Match *m = (Match *)ctx;
    // guidProduct.Data1 = MAKELONG(vendor id, product id)
    unsigned vid = LOWORD(inst->guidProduct.Data1);
    unsigned pid = HIWORD(inst->guidProduct.Data1);
    bool hit = false;
    if (m->vid != 0 || m->pid != 0) {
        hit = vid == m->vid && pid == m->pid;
    } else if (!m->name.empty()) {
        std::wstring a = lower(inst->tszProductName), b = lower(m->name);
        hit = a.find(b) != std::wstring::npos || b.find(a) != std::wstring::npos;
    }
    if (hit) {
        m->guid = inst->guidInstance;
        m->found = true;
        m->found_name = inst->tszProductName;
        return DIENUM_STOP;
    }
    return DIENUM_CONTINUE;
}

static BOOL CALLBACK enum_ff_axes(const DIDEVICEOBJECTINSTANCEW *obj, VOID *ctx) {
    // the first force feedback actuator is the steering axis
    if (obj->dwFlags & DIDOI_FFACTUATOR) {
        *(DWORD *)ctx = obj->dwOfs;
        return DIENUM_STOP;
    }
    return DIENUM_CONTINUE;
}

static void out(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stdout, fmt, ap);
    va_end(ap);
    fputc('\n', stdout);
    fflush(stdout);
}

static std::string narrow(const std::wstring &w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
    std::string s(n > 0 ? n - 1 : 0, '\0');
    if (n > 1) WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, &s[0], n, nullptr, nullptr);
    return s;
}

// --- effects ------------------------------------------------------------------

struct Effects {
    LPDIRECTINPUTEFFECT constant = nullptr, spring = nullptr, damper = nullptr, sine = nullptr, engine = nullptr;
    Params applied;
    DWORD engine_sent = 0;
    bool first = true;
};

static LONG to_di(float v) {
    if (v > 1.0f) v = 1.0f;
    if (v < -1.0f) v = -1.0f;
    return (LONG)lroundf(v * DI_FFNOMINALMAX);
}

static HRESULT make_effect(REFGUID type, void *specific, DWORD specific_size, LPDIRECTINPUTEFFECT *fx) {
    DWORD axes[1] = {g_axis_ofs};
    LONG dir[1] = {0};
    DIEFFECT e{};
    e.dwSize = sizeof(DIEFFECT);
    e.dwFlags = DIEFF_CARTESIAN | DIEFF_OBJECTOFFSETS;
    e.dwDuration = INFINITE;
    e.dwSamplePeriod = 0;
    e.dwGain = DI_FFNOMINALMAX;
    e.dwTriggerButton = DIEB_NOTRIGGER;
    e.dwTriggerRepeatInterval = 0;
    e.cAxes = 1;
    e.rgdwAxes = axes;
    e.rglDirection = dir;
    e.lpEnvelope = nullptr;
    e.cbTypeSpecificParams = specific_size;
    e.lpvTypeSpecificParams = specific;
    e.dwStartDelay = 0;
    HRESULT hr = g_dev->CreateEffect(type, &e, fx, nullptr);
    if (SUCCEEDED(hr)) (*fx)->Start(1, 0);
    return hr;
}

static HRESULT set_specific(LPDIRECTINPUTEFFECT fx, void *specific, DWORD size) {
    if (!fx) return S_OK;
    DIEFFECT e{};
    e.dwSize = sizeof(DIEFFECT);
    e.cbTypeSpecificParams = size;
    e.lpvTypeSpecificParams = specific;
    return fx->SetParameters(&e, DIEP_TYPESPECIFICPARAMS);
}

static DICONDITION condition(float k) {
    DICONDITION c{};
    c.lOffset = 0;
    c.lPositiveCoefficient = to_di(k);
    c.lNegativeCoefficient = to_di(k);
    c.dwPositiveSaturation = DI_FFNOMINALMAX;
    c.dwNegativeSaturation = DI_FFNOMINALMAX;
    c.lDeadBand = 0;
    return c;
}

static DIPERIODIC periodic(float amp, float hz) {
    DIPERIODIC p{};
    p.dwMagnitude = (DWORD)to_di(fabsf(amp));
    p.lOffset = 0;
    p.dwPhase = 0;
    if (hz < 1.0f) hz = 1.0f;
    p.dwPeriod = (DWORD)(1000000.0f / hz);
    return p;
}

static bool create_effects(Effects &fx) {
    DICONSTANTFORCE cf{0};
    HRESULT hr = make_effect(GUID_ConstantForce, &cf, sizeof(cf), &fx.constant);
    if (FAILED(hr)) return false;
    // the others are optional: a wheel without them still gets the constant force
    DICONDITION c = condition(0.0f);
    if (FAILED(make_effect(GUID_Spring, &c, sizeof(c), &fx.spring))) fx.spring = nullptr;
    if (FAILED(make_effect(GUID_Damper, &c, sizeof(c), &fx.damper))) fx.damper = nullptr;
    DIPERIODIC p = periodic(0.0f, 20.0f);
    if (FAILED(make_effect(GUID_Sine, &p, sizeof(p), &fx.sine))) fx.sine = nullptr;
    if (FAILED(make_effect(GUID_Sine, &p, sizeof(p), &fx.engine))) fx.engine = nullptr;
    return true;
}

static bool changed(float a, float b) { return fabsf(a - b) > 0.002f; }

static bool engine_due(const Effects &fx, const Params &p) {
    const Params &a = fx.applied;
    if (fx.first || (p.engine <= 0.0f && a.engine > 0.0f)) return true;
    if (GetTickCount() - fx.engine_sent < ENGINE_MS) return false;
    return fabsf(p.engine - a.engine) > 0.005f || fabsf(p.engine_hz - a.engine_hz) > 0.01f * a.engine_hz;
}

static void apply(Effects &fx, const Params &p) {
    HRESULT hr = S_OK;
    if (fx.first || changed(p.constant, fx.applied.constant)) {
        DICONSTANTFORCE cf{FORCE_SIGN * to_di(p.constant)};
        hr = set_specific(fx.constant, &cf, sizeof(cf));
    }
    if (fx.first || changed(p.spring, fx.applied.spring)) {
        DICONDITION c = condition(p.spring);
        set_specific(fx.spring, &c, sizeof(c));
    }
    if (fx.first || changed(p.damper, fx.applied.damper)) {
        DICONDITION c = condition(p.damper);
        set_specific(fx.damper, &c, sizeof(c));
    }
    if (fx.first || changed(p.rumble, fx.applied.rumble) || changed(p.rumble_hz, fx.applied.rumble_hz)) {
        DIPERIODIC per = periodic(p.rumble, p.rumble_hz);
        set_specific(fx.sine, &per, sizeof(per));
    }
    float engine = fx.applied.engine, engine_hz = fx.applied.engine_hz;
    if (engine_due(fx, p)) {
        DIPERIODIC per = periodic(p.engine, p.engine_hz);
        set_specific(fx.engine, &per, sizeof(per));
        fx.engine_sent = GetTickCount();
        engine = p.engine;
        engine_hz = p.engine_hz;
    }
    fx.applied = p;
    fx.applied.engine = engine;
    fx.applied.engine_hz = engine_hz;
    fx.first = false;
    if (hr == DIERR_INPUTLOST || hr == DIERR_NOTACQUIRED || hr == DIERR_NOTEXCLUSIVEACQUIRED) {
        // lost the device (e.g. another program took it): take it back
        g_dev->Acquire();
        fx.first = true;
        for (auto e : {fx.constant, fx.spring, fx.damper, fx.sine, fx.engine})
            if (e) e->Start(1, 0);
    }
}

static void release_effects(Effects &fx) {
    for (auto *e : {&fx.constant, &fx.spring, &fx.damper, &fx.sine, &fx.engine}) {
        if (*e) {
            (*e)->Stop();
            (*e)->Unload();
            (*e)->Release();
            *e = nullptr;
        }
    }
}

// --- stdin reader ------------------------------------------------------------------

static void reader() {
    char line[256];
    while (fgets(line, sizeof(line), stdin)) {
        if (line[0] == 'Q') break;
        if (line[0] == 'F') {
            Params p;
            if (sscanf_s(line + 1, "%f %f %f %f %f %f %f", &p.constant, &p.spring, &p.damper, &p.rumble, &p.rumble_hz,
                         &p.engine, &p.engine_hz) >= 3) {
                std::lock_guard<std::mutex> lk(g_mutex);
                g_params = p;
                g_last_cmd = GetTickCount();
            }
        }
    }
    g_quit = true;
}

// --- device -------------------------------------------------------------------------

static LONG read_axis() {
    DIJOYSTATE2 st{};
    g_dev->Poll();
    if (FAILED(g_dev->GetDeviceState(sizeof(st), &st))) return 0;
    if (g_axis_ofs == DIJOFS_Y) return st.lY;
    if (g_axis_ofs == DIJOFS_Z) return st.lZ;
    if (g_axis_ofs == DIJOFS_RX) return st.lRx;
    return st.lX;
}

static void pump() {
    MSG msg;
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
}

static void test_sequence(Effects &fx) {
    struct Step { const char *what; Params p; DWORD ms; };
    Step steps[] = {
        {"spring", {0.0f, 0.6f, 0.1f, 0.0f, 20.0f}, 1500},
        {"push+", {0.35f, 0.0f, 0.1f, 0.0f, 20.0f}, 700},
        {"spring", {0.0f, 0.6f, 0.1f, 0.0f, 20.0f}, 1200},
        {"push-", {-0.35f, 0.0f, 0.1f, 0.0f, 20.0f}, 700},
        {"spring", {0.0f, 0.6f, 0.1f, 0.0f, 20.0f}, 1200},
        {"rumble", {0.0f, 0.6f, 0.1f, 0.4f, 25.0f}, 800},
        {"idle", {0.0f, 0.3f, 0.1f, 0.0f, 20.0f, 0.04f, 60.0f}, 1500},
        {"3000 rpm", {0.0f, 0.3f, 0.1f, 0.0f, 20.0f, 0.15f, 200.0f}, 1500},
        {"6000 rpm", {0.0f, 0.3f, 0.1f, 0.0f, 20.0f, 0.25f, 400.0f}, 1500},
        {"off", {}, 200},
    };
    for (auto &s : steps) {
        LONG a0 = read_axis();
        apply(fx, s.p);
        DWORD t0 = GetTickCount();
        while (GetTickCount() - t0 < s.ms) {
            pump();
            Sleep(5);
        }
        out("TEST %s axis %ld -> %ld", s.what, a0, read_axis());
    }
}

int wmain(int argc, wchar_t **argv) {
    Match m;
    bool test = false, probe = false;
    for (int i = 1; i < argc; i++) {
        std::wstring a = argv[i];
        if (a == L"--vid" && i + 1 < argc) m.vid = (unsigned)wcstoul(argv[++i], nullptr, 0);
        else if (a == L"--pid" && i + 1 < argc) m.pid = (unsigned)wcstoul(argv[++i], nullptr, 0);
        else if (a == L"--name" && i + 1 < argc) m.name = argv[++i];
        else if (a == L"--test") test = true;
        else if (a == L"--probe") probe = true;
    }
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    // exclusive DirectInput access needs a top-level window; it stays hidden
    WNDCLASSW wc{};
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = hinst;
    wc.lpszClassName = L"StuntTrackRacerFfb";
    RegisterClassW(&wc);
    HWND hwnd = CreateWindowExW(WS_EX_TOOLWINDOW, wc.lpszClassName, L"ffb", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, hinst, nullptr);

    HRESULT hr = DirectInput8Create(hinst, DIRECTINPUT_VERSION, IID_IDirectInput8W, (void **)&g_di, nullptr);
    if (FAILED(hr)) { out("ERROR dinput 0x%08lx", (unsigned long)hr); return 2; }
    g_di->EnumDevices(DI8DEVCLASS_GAMECTRL, enum_devices, &m, DIEDFL_ATTACHEDONLY | DIEDFL_FORCEFEEDBACK);
    if (!m.found) { out("NODEVICE"); g_di->Release(); return 1; }
    g_dev_name = m.found_name;
    if (probe) { out("FOUND %s", narrow(g_dev_name).c_str()); g_di->Release(); return 0; }

    hr = g_di->CreateDevice(m.guid, &g_dev, nullptr);
    if (FAILED(hr)) { out("ERROR device 0x%08lx", (unsigned long)hr); return 2; }
    g_dev->SetDataFormat(&c_dfDIJoystick2);
    hr = g_dev->SetCooperativeLevel(hwnd, DISCL_EXCLUSIVE | DISCL_BACKGROUND);
    if (FAILED(hr)) { out("ERROR cooplevel 0x%08lx", (unsigned long)hr); return 2; }
    // the driver's own centring spring off: the game sets the forces
    DIPROPDWORD ac{};
    ac.diph.dwSize = sizeof(DIPROPDWORD);
    ac.diph.dwHeaderSize = sizeof(DIPROPHEADER);
    ac.diph.dwObj = 0;
    ac.diph.dwHow = DIPH_DEVICE;
    ac.dwData = DIPROPAUTOCENTER_OFF;
    g_dev->SetProperty(DIPROP_AUTOCENTER, &ac.diph);
    hr = g_dev->Acquire();
    if (FAILED(hr)) { out("ERROR acquire 0x%08lx", (unsigned long)hr); return 2; }

    // steering is the X axis on every wheel seen so far (the G923 lists a
    // Y actuator first that refuses effects); otherwise the first actuator
    Effects fx;
    g_axis_ofs = DIJOFS_X;
    if (!create_effects(fx)) {
        DWORD ofs = DIJOFS_X;
        g_dev->EnumObjects(enum_ff_axes, &ofs, DIDFT_AXIS);
        g_axis_ofs = ofs;
        if (ofs == DIJOFS_X || !create_effects(fx)) {
            out("ERROR effects");
            g_dev->Unacquire();
            return 2;
        }
    }
    out("READY %s", narrow(g_dev_name).c_str());

    if (test) {
        test_sequence(fx);
    } else {
        g_last_cmd = GetTickCount();
        std::thread(reader).detach();
        Params zero;
        while (!g_quit) {
            pump();
            Params p;
            DWORD last;
            {
                std::lock_guard<std::mutex> lk(g_mutex);
                p = g_params;
                last = g_last_cmd;
            }
            if (GetTickCount() - last > WATCHDOG_MS) p = zero;
            apply(fx, p);
            Sleep(2);
        }
    }
    apply(fx, Params{});
    release_effects(fx);
    g_dev->Unacquire();
    g_dev->Release();
    g_di->Release();
    out("BYE");
    return 0;
}
