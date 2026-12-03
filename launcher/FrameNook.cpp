#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <shellapi.h>
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

static constexpr wchar_t instance_name[] = L"Local\\FrameNook-5c2a6a52-5d4f-454b-b0f2-a20a82b9ef7a";
static constexpr wchar_t broker_class[] = L"FrameNook.Broker.5c2a6a52-5d4f-454b-b0f2-a20a82b9ef7a";
static constexpr ULONG_PTR open_videos_message = 1;
static constexpr DWORD startup_timeout = 12000;

class Handle {
public:
    explicit Handle(HANDLE value = nullptr) : value_(value) {}
    ~Handle() { reset(); }
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;

    HANDLE get() const { return value_; }
    explicit operator bool() const { return value_ && value_ != INVALID_HANDLE_VALUE; }
    void reset(HANDLE value = nullptr)
    {
        if (*this) CloseHandle(value_);
        value_ = value;
    }

private:
    HANDLE value_;
};

static int fail(const wchar_t* message)
{
    MessageBoxW(nullptr, message, L"FrameNook", MB_OK | MB_ICONERROR);
    return 1;
}

// Quote each argument for the Windows command-line parser, including trailing backslashes.
static void append_argument(std::wstring& command, std::wstring_view argument)
{
    if (!command.empty()) command += L' ';
    command += L'"';
    size_t slashes = 0;
    for (wchar_t character : argument) {
        if (character == L'\\') {
            ++slashes;
            continue;
        }
        command.append(character == L'"' ? 2 * slashes + 1 : slashes, L'\\');
        command += character;
        slashes = 0;
    }
    command.append(2 * slashes, L'\\');
    command += L'"';
}

static std::wstring absolute_argument(const wchar_t* argument)
{
    std::wstring path(argument);
    if (path.empty() || path.find(L"://") != std::wstring::npos) return path;
    std::wstring full(32768, L'\0');
    const DWORD length = GetFullPathNameW(argument, static_cast<DWORD>(full.size()), full.data(), nullptr);
    if (!length || length >= full.size()) return path;
    full.resize(length);
    return full;
}

// Only the launcher and its engine receive handles to this connected pipe.
static bool make_engine_pipe(Handle& server, Handle& child)
{
    GUID id{};
    if (FAILED(CoCreateGuid(&id))) return false;
    wchar_t suffix[40]{};
    if (!StringFromGUID2(id, suffix, ARRAYSIZE(suffix))) return false;
    const std::wstring name = std::wstring(L"\\\\.\\pipe\\FrameNook.Engine.") + suffix;
    server.reset(CreateNamedPipeW(name.c_str(),
        PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED | FILE_FLAG_FIRST_PIPE_INSTANCE,
        PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_REJECT_REMOTE_CLIENTS, 1, 65536, 65536, 0, nullptr));
    if (!server) return false;
    SECURITY_ATTRIBUTES inherit{sizeof(inherit), nullptr, TRUE};
    child.reset(CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, &inherit, OPEN_EXISTING,
                            FILE_FLAG_OVERLAPPED, nullptr));
    if (!child) return false;
    OVERLAPPED connection{};
    return ConnectNamedPipe(server.get(), &connection) || GetLastError() == ERROR_PIPE_CONNECTED;
}

static bool transfer(HANDLE pipe, void* buffer, DWORD size, DWORD& count, bool writing)
{
    Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    if (!event) return false;
    OVERLAPPED operation{};
    operation.hEvent = event.get();
    const BOOL complete = writing ? WriteFile(pipe, buffer, size, &count, &operation)
                                  : ReadFile(pipe, buffer, size, &count, &operation);
    if (complete) return true;
    if (GetLastError() != ERROR_IO_PENDING) return false;
    if (GetOverlappedResultEx(pipe, &operation, &count, 800, FALSE)) return true;
    CancelIoEx(pipe, &operation);
    GetOverlappedResult(pipe, &operation, &count, TRUE);
    return false;
}

struct Broker {
    HANDLE pipe = nullptr;
    DWORD engine_id = 0;
    unsigned request_number = 0;
    std::string pending;

    std::string request(std::string command)
    {
        const auto number = std::to_string(++request_number);
        command = "{\"command\":" + command + ",\"request_id\":" + number + "}\n";
        DWORD count = 0;
        if (!transfer(pipe, command.data(), static_cast<DWORD>(command.size()), count, true) ||
            count != command.size()) return {};

        const auto deadline = GetTickCount64() + 800;
        const std::string id = "\"request_id\":" + number;
        do {
            size_t line_end;
            while ((line_end = pending.find('\n')) != std::string::npos) {
                std::string line = pending.substr(0, line_end);
                pending.erase(0, line_end + 1);
                if (line.find(id + ",") != std::string::npos ||
                    line.find(id + "}") != std::string::npos) return line;
            }
            DWORD available = 0;
            if (!PeekNamedPipe(pipe, nullptr, 0, nullptr, &available, nullptr)) break;
            if (available == 0) {
                Sleep(10);
                continue;
            }
            char buffer[4096];
            if (!transfer(pipe, buffer, available < sizeof(buffer) ? available : sizeof(buffer),
                          count, false)) break;
            pending.append(buffer, count);
        } while (GetTickCount64() < deadline);
        return {};
    }
};

static bool append_json_path(std::string& command, std::wstring_view path)
{
    const int length = static_cast<int>(path.size());
    const int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, path.data(), length,
                                           nullptr, 0, nullptr, nullptr);
    if (!bytes) return false;
    std::string text(static_cast<size_t>(bytes), '\0');
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, path.data(), length, text.data(), bytes,
                        nullptr, nullptr);
    command += ",\"";
    for (unsigned char character : text) {
        if (character < 32) return false;
        if (character == '\\' || character == '"') command += '\\';
        command += static_cast<char>(character);
    }
    command += '"';
    return true;
}

static bool open_videos(Broker& broker, std::wstring_view paths)
{
    std::string command = "[\"script-message-to\",\"player\",\"launcher-open-videos\"";
    while (!paths.empty()) {
        const size_t end = paths.find(L'\0');
        if (end == std::wstring_view::npos || !end || !append_json_path(command, paths.substr(0, end))) return false;
        paths.remove_prefix(end + 1);
    }
    return broker.request(command + "]").find("\"error\":\"success\"") != std::string::npos;
}

static LRESULT CALLBACK broker_window(HWND window, UINT message, WPARAM sender, LPARAM contents)
{
    if (message == WM_NCCREATE) {
        const auto* create = reinterpret_cast<const CREATESTRUCTW*>(contents);
        SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    if (message != WM_COPYDATA) return DefWindowProcW(window, message, sender, contents);
    auto* broker = reinterpret_cast<Broker*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    const auto* packet = reinterpret_cast<const COPYDATASTRUCT*>(contents);
    if (!broker || !packet || packet->dwData != open_videos_message ||
        packet->cbData % sizeof(wchar_t) || packet->cbData > 65536) return 0;
    if (!packet->cbData) return broker->engine_id;
    if (!packet->lpData) return 0;

    const std::wstring_view paths(static_cast<const wchar_t*>(packet->lpData), packet->cbData / sizeof(wchar_t));
    return open_videos(*broker, paths) ? broker->engine_id : 0;
}

struct PlayerWindow {
    DWORD process;
    HWND window = nullptr;
};

static BOOL CALLBACK find_player_window(HWND window, LPARAM target)
{
    auto* player = reinterpret_cast<PlayerWindow*>(target);
    DWORD owner = 0;
    GetWindowThreadProcessId(window, &owner);
    if (owner != player->process || !IsWindowVisible(window) || GetWindow(window, GW_OWNER)) return TRUE;
    player->window = window;
    return FALSE;
}

static void show_player(DWORD engine)
{
    PlayerWindow player{engine};
    const auto deadline = GetTickCount64() + 1000;
    do {
        EnumWindows(find_player_window, reinterpret_cast<LPARAM>(&player));
        if (player.window) {
            if (IsIconic(player.window)) ShowWindowAsync(player.window, SW_RESTORE);
            if (!SetForegroundWindow(player.window)) {
                FLASHWINFO attention{sizeof(attention), player.window, FLASHW_TRAY, 2, 0};
                FlashWindowEx(&attention);
            }
            return;
        }
        Sleep(25);
    } while (GetTickCount64() < deadline);
}

static int run_owner(HINSTANCE instance, const std::wstring& directory, std::wstring_view paths)
{
    Handle job(CreateJobObjectW(nullptr, nullptr));
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION lifetime{};
    lifetime.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!job || !SetInformationJobObject(job.get(), JobObjectExtendedLimitInformation,
                                        &lifetime, sizeof(lifetime))) {
        return fail(L"Could not reserve the single FrameNook playback session.");
    }

    Handle pipe, child_pipe;
    if (!make_engine_pipe(pipe, child_pipe)) return fail(L"Could not connect to the bundled playback engine.");

    const std::wstring runtime = directory + L"runtime\\FrameNook.exe";
    std::wstring command;
    append_argument(command, runtime);
    append_argument(command, L"--config-dir=" + directory + L"config");
    append_argument(command, L"--input-ipc-client=handle://" +
                    std::to_wstring(reinterpret_cast<uintptr_t>(child_pipe.get())));
    SIZE_T bytes = 0;
    InitializeProcThreadAttributeList(nullptr, 2, 0, &bytes);
    std::vector<unsigned char> attributes(bytes);
    auto attribute_list = reinterpret_cast<PPROC_THREAD_ATTRIBUTE_LIST>(attributes.data());
    if (!InitializeProcThreadAttributeList(attribute_list, 2, 0, &bytes)) {
        return fail(L"Could not prepare the playback engine's connection.");
    }
    HANDLE inherited = child_pipe.get();
    HANDLE engine_job = job.get();
    if (!UpdateProcThreadAttribute(attribute_list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                                   &inherited, sizeof(inherited), nullptr, nullptr) ||
        !UpdateProcThreadAttribute(attribute_list, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST,
                                   &engine_job, sizeof(engine_job), nullptr, nullptr)) {
        DeleteProcThreadAttributeList(attribute_list);
        return fail(L"Could not prepare the playback engine's connection.");
    }
    STARTUPINFOEXW startup{};
    startup.StartupInfo.cb = sizeof(startup);
    startup.lpAttributeList = attribute_list;
    PROCESS_INFORMATION process{};
    const BOOL started = CreateProcessW(runtime.c_str(), command.data(), nullptr, nullptr, TRUE,
        EXTENDED_STARTUPINFO_PRESENT, nullptr, nullptr, &startup.StartupInfo, &process);
    DeleteProcThreadAttributeList(attribute_list);
    if (!started) {
        return fail(L"Windows could not start the bundled playback engine.");
    }
    Handle engine(process.hProcess);
    CloseHandle(process.hThread);
    child_pipe.reset();

    Broker broker{pipe.get(), process.dwProcessId, 0, {}};
    broker.request("[\"disable_event\",\"all\"]");
    const auto deadline = GetTickCount64() + startup_timeout;
    bool ready = false;
    do {
        const auto reply = broker.request("[\"get_property\",\"user-data/framenook-launcher-ready\"]");
        ready = reply.find("\"data\":true") != std::string::npos;
        if (ready) break;
        if (WaitForSingleObject(engine.get(), 40) == WAIT_OBJECT_0) return 1;
    } while (GetTickCount64() < deadline);
    if (!ready) {
        job.reset();
        WaitForSingleObject(engine.get(), INFINITE);
        return fail(L"FrameNook did not finish starting. Close this message and open it again.");
    }
    if (!paths.empty() && !open_videos(broker, paths)) {
        job.reset();
        WaitForSingleObject(engine.get(), INFINITE);
        return fail(L"FrameNook could not open the selected files.");
    }

    WNDCLASSW window_class{};
    window_class.lpfnWndProc = broker_window;
    window_class.hInstance = instance;
    window_class.lpszClassName = broker_class;
    if (!RegisterClassW(&window_class)) {
        job.reset();
        WaitForSingleObject(engine.get(), INFINITE);
        return fail(L"Could not register the FrameNook playback session.");
    }
    const HWND window = CreateWindowExW(0, broker_class, L"", WS_POPUP, 0, 0, 0, 0,
                                       nullptr, nullptr, instance, &broker);
    if (!window) {
        job.reset();
        WaitForSingleObject(engine.get(), INFINITE);
        return fail(L"Could not open the FrameNook playback session.");
    }

    HANDLE child = engine.get();
    while (MsgWaitForMultipleObjects(1, &child, FALSE, INFINITE, QS_ALLINPUT) == WAIT_OBJECT_0 + 1) {
        MSG message{};
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&message);
    }
    DestroyWindow(window);
    return 0;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int)
{
    int count = 0;
    wchar_t** arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    if (!arguments) return fail(L"Could not read the selected video path.");
    std::wstring packet;
    for (int index = 1; index < count; ++index) {
        const auto path = absolute_argument(arguments[index]);
        if (path.empty()) continue;
        packet += path;
        packet += L'\0';
    }
    LocalFree(arguments);
    if (packet.size() > 32768) return fail(L"Choose fewer video files.");

    Handle mutex(CreateMutexW(nullptr, FALSE, instance_name));
    if (!mutex) return fail(L"Could not reserve the FrameNook playback session.");
    const auto deadline = GetTickCount64() + startup_timeout + 1800;
    do {
        const DWORD wait = WaitForSingleObject(mutex.get(), 0);
        if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) {
            std::wstring location(32768, L'\0');
            const DWORD length = GetModuleFileNameW(nullptr, location.data(), static_cast<DWORD>(location.size()));
            if (!length || length >= location.size()) return fail(L"Could not find the FrameNook folder.");
            location.resize(length);
            std::wstring directory = location.substr(0, location.find_last_of(L'\\') + 1);
            constexpr std::wstring_view development_folder = L"\\artifacts\\";
            if (directory.size() >= development_folder.size() &&
                directory.compare(directory.size() - development_folder.size(), development_folder.size(),
                                  development_folder) == 0 &&
                GetFileAttributesW((directory + L"config\\mpv.conf").c_str()) == INVALID_FILE_ATTRIBUTES) {
                directory.resize(directory.size() - development_folder.size() + 1);
            }
            if (GetFileAttributesW((directory + L"runtime\\FrameNook.exe").c_str()) == INVALID_FILE_ATTRIBUTES ||
                GetFileAttributesW((directory + L"config\\mpv.conf").c_str()) == INVALID_FILE_ATTRIBUTES) {
                return fail(L"Extract the whole FrameNook folder so that config and runtime are beside the executable.");
            }
            const int result = run_owner(instance, directory, packet);
            ReleaseMutex(mutex.get());
            return result;
        }
        if (wait != WAIT_TIMEOUT) break;

        const HWND active = FindWindowW(broker_class, nullptr);
        if (active) {
            COPYDATASTRUCT data{open_videos_message, static_cast<DWORD>(packet.size() * sizeof(wchar_t)),
                                packet.empty() ? nullptr : packet.data()};
            DWORD_PTR engine = 0;
            if (SendMessageTimeoutW(active, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
                                    SMTO_ABORTIFHUNG | SMTO_ERRORONEXIT, 2500, &engine)) {
                if (!engine) return fail(L"FrameNook could not open the selected files in the existing player.");
                show_player(static_cast<DWORD>(engine));
                return 0;
            }
            if (GetLastError() != ERROR_INVALID_WINDOW_HANDLE && IsWindow(active)) break;
        }
        Sleep(40);
    } while (GetTickCount64() < deadline);
    return fail(L"The existing FrameNook player is busy. Try again after it finishes starting or closes.");
}
