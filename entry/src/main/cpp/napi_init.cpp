#include "napi/native_api.h"
#include <dlfcn.h>
#include <hilog/log.h>
#include <cstdint>
#include <mutex>
#include <string>

namespace {
using Query = char* (*)();
using Configure = char* (*)(char*);
using Status = char* (*)(int);
using Stop = void (*)(int);
using Release = void (*)(char*);
using Shutdown = void (*)();

napi_value init(napi_env env, napi_value exports);

struct Library {
    std::mutex loaderMutex;
    std::string loadError;
    void* load() {
        std::lock_guard<std::mutex> guard(loaderMutex);
        if (dlsym(RTLD_DEFAULT, "GBTailcatFree")) return RTLD_DEFAULT;
        const char* soname = "libRokTailcat.so";
        auto open = [&](const std::string& path) -> void* {
            if (void* handle = dlopen(path.c_str(), RTLD_LAZY)) { loadError.clear(); return handle; }
            if (const char* error = dlerror()) {
                if (!loadError.empty()) loadError += "; ";
                loadError += error;
            }
            return nullptr;
        };
        if (void* handle = open(soname)) return handle;
        Dl_info info{};
        if (dladdr(reinterpret_cast<const void*>(&init), &info) && info.dli_fname) {
            std::string path(info.dli_fname);
            auto slash = path.rfind('/');
            if (slash != std::string::npos) {
                if (void* handle = open(path.substr(0, slash + 1) + soname)) return handle;
            }
        }
#if defined(__x86_64__)
        constexpr auto bundleLib = "/data/storage/el1/bundle/libs/x86_64/";
#else
        constexpr auto bundleLib = "/data/storage/el1/bundle/libs/arm64/";
#endif
        void* loaded = open(std::string(bundleLib) + soname);
        if (!loaded) OH_LOG_Print(LOG_APP, LOG_WARN, 0x0D00, "RokNative", "Tailcat load failed: %{private}s", loadError.c_str());
        return loaded;
    }
    void* library = load();
    template<typename T> T symbol(const char* name) {
        std::lock_guard<std::mutex> guard(loaderMutex);
        if (!loadError.empty()) return nullptr;
        dlerror();
        void* address = dlsym(library, name);
        if (const char* error = dlerror()) {
            OH_LOG_Print(LOG_APP, LOG_WARN, 0x0D00, "RokNative", "Symbol %{public}s unavailable: %{private}s", name, error);
            return nullptr;
        }
        return reinterpret_cast<T>(address);
    }
    Query identity = symbol<Query>("GBTailcatIdentity");
    Configure start = symbol<Configure>("GBTailcatStart");
    Status status = symbol<Status>("GBTailcatStatus");
    Stop stop = symbol<Stop>("GBTailcatStop");
    Release release = symbol<Release>("GBTailcatFree");
    Configure bridgeStart = symbol<Configure>("RBProxyStart");
    Configure bridgeUpdate = symbol<Configure>("RBProxyUpdate");
    Query bridgeStatus = symbol<Query>("RBProxyStatus");
    Shutdown bridgeStop = symbol<Shutdown>("RBProxyStop");
};

const Library& api() { static const Library instance; return instance; }

napi_value text(napi_env env, char* owned, const char* fallback) {
    napi_value result = nullptr;
    napi_create_string_utf8(env, owned ? owned : fallback, NAPI_AUTO_LENGTH, &result);
    if (owned) api().release(owned);
    return result;
}
napi_value undefined(napi_env env) {
    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}
napi_value argument(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value value = nullptr;
    napi_get_cb_info(env, info, &argc, &value, nullptr, nullptr);
    return argc ? value : nullptr;
}
int handle(napi_env env, napi_callback_info info) {
    int32_t value = 0;
    napi_value arg = argument(env, info);
    if (arg) napi_get_value_int32(env, arg, &value);
    return value;
}
napi_value configure(napi_env env, napi_callback_info info, Configure function) {
    char* result = nullptr;
    if (function && api().release) {
        napi_value arg = argument(env, info);
        size_t length = 0;
        if (arg && napi_get_value_string_utf8(env, arg, nullptr, 0, &length) == napi_ok) {
            std::string input(length + 1, '\0');
            if (napi_get_value_string_utf8(env, arg, input.data(), input.size(), &length) == napi_ok)
                result = function(input.data());
        }
    }
    if (result) return text(env, result, "");
    std::string error = "{\"ok\":false,\"error\":\"Native transport unavailable";
    if (!api().loadError.empty()) error += ": ";
    for (unsigned char ch : api().loadError) {
        if (ch == '"' || ch == '\\') error += '\\';
        error += ch < 0x20 ? ' ' : static_cast<char>(ch);
    }
    error += "\"}";
    return text(env, nullptr, error.c_str());
}
napi_value identity(napi_env env, napi_callback_info) {
    return text(env, api().identity && api().release ? api().identity() : nullptr, "");
}
napi_value start(napi_env env, napi_callback_info info) { return configure(env, info, api().start); }
napi_value status(napi_env env, napi_callback_info info) {
    return text(env, api().status && api().release ? api().status(handle(env, info)) : nullptr,
                "{\"state\":\"error\",\"error\":\"Tailcat unavailable\"}");
}
napi_value stop(napi_env env, napi_callback_info info) {
    if (api().stop) api().stop(handle(env, info));
    return undefined(env);
}
napi_value bridgeStart(napi_env env, napi_callback_info info) { return configure(env, info, api().bridgeStart); }
napi_value bridgeUpdate(napi_env env, napi_callback_info info) { return configure(env, info, api().bridgeUpdate); }
napi_value bridgeStatus(napi_env env, napi_callback_info) {
    return text(env, api().bridgeStatus && api().release ? api().bridgeStatus() : nullptr, "{\"running\":false}");
}
napi_value bridgeStop(napi_env env, napi_callback_info) {
    if (api().bridgeStop) api().bridgeStop();
    return undefined(env);
}
napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor methods[] = {
        {"tailcatIdentity", nullptr, identity, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tailcatStart", nullptr, start, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tailcatStatus", nullptr, status, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tailcatStop", nullptr, stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"vncBridgeStart", nullptr, bridgeStart, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"vncBridgeUpdate", nullptr, bridgeUpdate, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"vncBridgeStatus", nullptr, bridgeStatus, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"vncBridgeStop", nullptr, bridgeStop, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
    return exports;
}
napi_module module = {1, 0, nullptr, init, "rokbot_native", nullptr, {0}};
}

extern "C" __attribute__((constructor)) void RegisterRokbotNativeModule() { napi_module_register(&module); }
