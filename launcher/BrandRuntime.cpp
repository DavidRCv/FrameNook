#define WIN32_LEAN_AND_MEAN
#define UNICODE
#include <windows.h>
#include <cstdio>
#include <cwchar>

static constexpr WORD resource_language = MAKELANGID(LANG_ENGLISH, SUBLANG_ENGLISH_US);

static BOOL copy_resource(HMODULE source, HANDLE target, LPCWSTR type,
                          LPCWSTR source_name, LPCWSTR target_name)
{
    const HRSRC resource = FindResourceExW(source, type, source_name, resource_language);
    if (!resource) return FALSE;
    const HGLOBAL loaded = LoadResource(source, resource);
    if (!loaded) return FALSE;
    return UpdateResourceW(target, type, target_name, resource_language,
                           LockResource(loaded), SizeofResource(source, resource));
}

static BOOL CALLBACK copy_icon(HMODULE source, LPCWSTR type, LPWSTR name, LONG_PTR target)
{
    return copy_resource(source, reinterpret_cast<HANDLE>(target), type, name, name);
}

static int fail(const wchar_t* operation, DWORD error)
{
    std::fwprintf(stderr, L"%ls failed (Windows error %lu).\n", operation, error);
    return 1;
}

int wmain(int argc, wchar_t** argv)
{
    if (argc != 3) {
        std::fwprintf(stderr, L"Usage: BrandRuntime.exe <launcher> <staged engine>\n");
        return 1;
    }

    const HMODULE source = LoadLibraryExW(argv[1], nullptr,
                                         LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE);
    if (!source) return fail(L"Reading FrameNook branding", GetLastError());

    const HANDLE target = BeginUpdateResourceW(argv[2], FALSE);
    if (!target) {
        const DWORD error = GetLastError();
        FreeLibrary(source);
        return fail(L"Opening the staged engine resources", error);
    }

    // mpv loads this group by name. Its image IDs refer to the copied launcher icons.
    const BOOL staged = EnumResourceNamesW(source, RT_ICON, copy_icon, reinterpret_cast<LONG_PTR>(target)) &&
                        copy_resource(source, target, RT_GROUP_ICON, MAKEINTRESOURCEW(101), L"IDI_ICON1") &&
                        copy_resource(source, target, RT_VERSION, MAKEINTRESOURCEW(1), MAKEINTRESOURCEW(1));
    DWORD error = staged ? ERROR_SUCCESS : GetLastError();
    const BOOL saved = EndUpdateResourceW(target, !staged);
    if (staged && !saved) error = GetLastError();
    FreeLibrary(source);

    return staged && saved ? 0 : fail(L"Writing FrameNook branding", error);
}
