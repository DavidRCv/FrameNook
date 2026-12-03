#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <string>
#include <string_view>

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

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int)
{
    std::wstring location(32768, L'\0');
    DWORD length = GetModuleFileNameW(nullptr, location.data(), static_cast<DWORD>(location.size()));
    if (length == 0 || length >= location.size()) return fail(L"Could not find the FrameNook folder.");
    location.resize(length);
    std::wstring directory = location.substr(0, location.find_last_of(L'\\') + 1);
    constexpr std::wstring_view development_folder = L"\\artifacts\\";
    if (directory.size() >= development_folder.size() &&
        directory.compare(directory.size() - development_folder.size(), development_folder.size(),
                          development_folder) == 0 &&
        GetFileAttributesW((directory + L"config\\mpv.conf").c_str()) == INVALID_FILE_ATTRIBUTES) {
        directory.resize(directory.size() - development_folder.size() + 1);
    }
    const std::wstring runtime = directory + L"runtime\\FrameNook.exe";
    if (GetFileAttributesW(runtime.c_str()) == INVALID_FILE_ATTRIBUTES ||
        GetFileAttributesW((directory + L"config\\mpv.conf").c_str()) == INVALID_FILE_ATTRIBUTES) {
        return fail(L"Extract the whole FrameNook folder so that config and runtime are beside the executable.");
    }

    int count = 0;
    wchar_t** arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    if (!arguments) return fail(L"Could not read the selected video path.");
    std::wstring command;
    append_argument(command, runtime);
    append_argument(command, L"--config-dir=" + directory + L"config");
    if (count > 1) {
        append_argument(command, L"--");
        for (int index = 1; index < count; ++index) append_argument(command, arguments[index]);
    }
    LocalFree(arguments);

    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(runtime.c_str(), command.data(), nullptr, nullptr, FALSE, 0,
                        nullptr, nullptr, &startup, &process)) {
        return fail(L"Windows could not start the bundled playback engine.");
    }
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return 0;
}
