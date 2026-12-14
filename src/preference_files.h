// SPDX-License-Identifier: MIT
#pragma once
#include <filesystem>

namespace bastion {
// The host supplies character directories in UTF-8. A sibling used during
// replacement can cross MAX_PATH even when the final filename fits.
inline std::filesystem::path settings_directory(std::filesystem::path path) {
#ifdef _WIN32
    if (path.is_absolute()) {
        path = path.lexically_normal().make_preferred();
        const auto& native = path.native();
        if (!native.starts_with(L"\\\\?\\") && !native.starts_with(L"\\\\.\\")) {
            path = native.starts_with(L"\\\\") ? L"\\\\?\\UNC\\" + native.substr(2) : L"\\\\?\\" + native;
        }
    }
#endif
    return path;
}

// A leftover backup may be the only complete copy. Preserve it through
// replacement even when a truncated primary also exists.
inline bool replace_settings(const std::filesystem::path& temporary, const std::filesystem::path& target) {
    auto backup = target;
    backup += ".previous";
    std::error_code error, cleanup;
    const auto valid_or_missing = [&](const auto& file) {
        const bool exists = std::filesystem::exists(file, error);
        return !error && (!exists || std::filesystem::is_regular_file(file, error));
    };
    if (!valid_or_missing(target) || !valid_or_missing(backup)) {
        std::filesystem::remove(temporary, cleanup);
        return false;
    }
    bool rotated = false;
    if (std::filesystem::exists(target, error) && !error && !std::filesystem::exists(backup, error) && !error) {
        std::filesystem::rename(target, backup, error);
        rotated = !error;
    }
    if (!error) std::filesystem::rename(temporary, target, error);
    if (error) {
        if (rotated) std::filesystem::rename(backup, target, cleanup);
        std::filesystem::remove(temporary, cleanup);
        return false;
    }
    std::filesystem::remove(backup, cleanup);
    return true;
}
} // namespace bastion
