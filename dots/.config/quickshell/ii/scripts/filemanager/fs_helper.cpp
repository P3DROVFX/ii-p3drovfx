// Native C++17 filesystem helper for the standalone ii File Manager app.
// Pure standard C++17 + POSIX (zero external library dependencies: builds cleanly on
// Arch, Fedora, and derivatives with only g++ or clang++).
//
// Commands (JSON stdout, exit 0 on ok / 1 on error):
//   ping
//   list          --path <dir> [--hidden 0|1]
//   search        --root <dir> --query <q> [--hidden 0|1] [--limit 200]
//   roots
//   trash-list
//   trash         --paths-json <json>
//   trash-restore --names-json <json>
//   trash-delete  --names-json <json>
//   trash-empty
//   recent        [--limit 36]
//   mkdir         --parent <dir> [--name <name>]
//   touch         --parent <dir> --name <name>
//   rename        --path <path> --name <newName>
//   meta          --path <path>
//   du            --path <dir> [--limit 6]
//   eject         --mount <mountPoint>
//   compress      --paths-json <json> --dest <archivePath>
//   extract       --path <archivePath> --dest <dir>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <dirent.h>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <pwd.h>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/wait.h>
#include <unistd.h>
#include <unordered_set>
#include <vector>

namespace fs = std::filesystem;

// ── Minimal JSON escaping & parsing helpers ──────────────────────────────

static std::string jesc(const std::string &s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (unsigned char c : s) {
        switch (c) {
            case '"':  out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b";  break;
            case '\f': out += "\\f";  break;
            case '\n': out += "\\n";  break;
            case '\r': out += "\\r";  break;
            case '\t': out += "\\t";  break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
        }
    }
    return out;
}

static std::string jstr(const std::string &s) {
    return "\"" + jesc(s) + "\"";
}

static std::vector<std::string> parse_json_string_array(const std::string &json) {
    std::vector<std::string> res;
    size_t i = 0, n = json.size();
    while (i < n) {
        if (json[i] == '"') {
            ++i;
            std::string cur;
            while (i < n && json[i] != '"') {
                if (json[i] == '\\' && i + 1 < n) {
                    ++i;
                    switch (json[i]) {
                        case '"':  cur.push_back('"'); break;
                        case '\\': cur.push_back('\\'); break;
                        case '/':  cur.push_back('/'); break;
                        case 'n':  cur.push_back('\n'); break;
                        case 'r':  cur.push_back('\r'); break;
                        case 't':  cur.push_back('\t'); break;
                        default:   cur.push_back(json[i]); break;
                    }
                } else {
                    cur.push_back(json[i]);
                }
                ++i;
            }
            res.push_back(std::move(cur));
        }
        ++i;
    }
    return res;
}

static std::string to_lower(std::string s) {
    for (char &c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

static std::string ext_of(const std::string &name) {
    auto dot = name.rfind('.');
    if (dot == std::string::npos || dot == 0 || dot + 1 >= name.size()) return "";
    return name.substr(dot + 1);
}

static std::string kind_from_name(const std::string &name, bool is_dir) {
    if (is_dir) return "folder";
    std::string e = to_lower(ext_of(name));
    static const std::unordered_set<std::string> img = {
        "jpg","jpeg","png","webp","gif","bmp","heic","heif","avif","svg","raw","cr3","nef","arw","dng","tiff","tif","ico"
    };
    static const std::unordered_set<std::string> vid = {"mp4","mov","mkv","webm","avi","m4v","flv","wmv","ogv","3gp"};
    static const std::unordered_set<std::string> aud = {"mp3","flac","wav","ogg","m4a","opus","aac","wma","aiff"};
    static const std::unordered_set<std::string> doc = {"docx","odt","doc","rtf"};
    static const std::unordered_set<std::string> sht = {"xlsx","ods","csv","tsv","xls"};
    static const std::unordered_set<std::string> sld = {"pptx","odp","key","ppt"};
    static const std::unordered_set<std::string> cod = {
        "ts","tsx","js","jsx","mjs","cjs","json","py","rs","qml","sh","bash","zsh","fish",
        "css","scss","html","htm","xml","yaml","yml","toml","conf","ini","lua","c","cc","cpp","h","hpp",
        "go","java","kt","kts","swift","rb","php","sql","cmake","nix","zig"
    };
    static const std::unordered_set<std::string> arc = {"zip","tar","gz","tgz","bz2","xz","7z","rar","zst","lz4"};
    static const std::unordered_set<std::string> app = {"deb","exe","appimage","flatpak","desktop","apk","rpm","msi","dmg","pkg"};
    static const std::unordered_set<std::string> des = {"fig","sketch","psd","blend","kra","xcf","ai","indd","afdesign","afphoto"};
    static const std::unordered_set<std::string> iso = {"iso","img","qcow2","vdi","vmdk"};

    if (img.count(e)) return "image";
    if (vid.count(e)) return "video";
    if (aud.count(e)) return "audio";
    if (e == "pdf")   return "pdf";
    if (doc.count(e)) return "doc";
    if (sht.count(e)) return "sheet";
    if (sld.count(e)) return "slides";
    if (cod.count(e)) return "code";
    if (arc.count(e)) return "archive";
    if (app.count(e)) return "app";
    if (des.count(e)) return "design";
    if (iso.count(e)) return "iso";
    return "text";
}

static std::string home_dir() {
    const char *h = std::getenv("HOME");
    if (h && *h) return std::string(h);
    struct passwd *pw = getpwuid(getuid());
    return pw && pw->pw_dir ? std::string(pw->pw_dir) : "/";
}

static std::string expand_path(std::string p) {
    if (p.rfind("file://", 0) == 0) p = p.substr(7);
    if (p == "~") return home_dir();
    if (p.rfind("~/", 0) == 0) return home_dir() + p.substr(1);
    while (p.size() > 1 && p.back() == '/') p.pop_back();
    return p;
}

static std::string url_decode(const std::string &in) {
    std::string out;
    out.reserve(in.size());
    for (size_t i = 0; i < in.size(); ++i) {
        if (in[i] == '%' && i + 2 < in.size() &&
            std::isxdigit(static_cast<unsigned char>(in[i + 1])) &&
            std::isxdigit(static_cast<unsigned char>(in[i + 2]))) {
            int val = std::stoi(in.substr(i + 1, 2), nullptr, 16);
            out.push_back(static_cast<char>(val));
            i += 2;
        } else {
            out.push_back(in[i]);
        }
    }
    return out;
}

// Run a subprocess safely via fork+execvp (no shell injection), capturing stdout with size cap.
static int run_cmd(const std::vector<std::string> &args, std::string &stdout_out, size_t max_bytes = 2 * 1024 * 1024) {
    int pipefd[2];
    if (pipe(pipefd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pipefd[0]);
        close(pipefd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pipefd[0]);
        dup2(pipefd[1], STDOUT_FILENO);
        int devnull = open("/dev/null", 0);
        if (devnull >= 0) {
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        close(pipefd[1]);
        std::vector<char *> argv;
        argv.reserve(args.size() + 1);
        for (const auto &a : args) argv.push_back(const_cast<char *>(a.c_str()));
        argv.push_back(nullptr);
        execvp(argv[0], argv.data());
        _exit(127);
    }
    close(pipefd[1]);
    stdout_out.clear();
    char buf[8192];
    ssize_t n;
    while ((n = read(pipefd[0], buf, sizeof(buf))) > 0) {
        if (stdout_out.size() < max_bytes) {
            size_t take = std::min(static_cast<size_t>(n), max_bytes - stdout_out.size());
            stdout_out.append(buf, take);
        }
    }
    close(pipefd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static long long stat_mtime_ms(const struct stat &st) {
    return static_cast<long long>(st.st_mtim.tv_sec) * 1000LL +
           static_cast<long long>(st.st_mtim.tv_nsec) / 1000000LL;
}

// Fast single-level scan of a subfolder for childCount and up to 2 image previews (for FolderArt).
static void peek_folder(const std::string &dir_path, bool show_hidden, int &child_count, std::vector<std::string> &previews) {
    child_count = 0;
    previews.clear();
    DIR *d = opendir(dir_path.c_str());
    if (!d) return;
    struct dirent *ent;
    int scanned = 0;
    while ((ent = readdir(d)) != nullptr) {
        const char *name = ent->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) continue;
        if (!show_hidden && name[0] == '.') continue;
        ++child_count;
        if (previews.size() < 2 && scanned < 64) {
            std::string nm(name);
            if (kind_from_name(nm, false) == "image") {
                std::string full = (dir_path == "/" ? "" : dir_path) + "/" + nm;
                previews.push_back(std::move(full));
            }
        }
        ++scanned;
        if (scanned >= 512) break; // keep large dir peek O(1)
    }
    closedir(d);
}

static void append_item_json(std::string &out, const std::string &full_path, const std::string &name,
                             const struct stat &lst, const struct stat &st,
                             bool is_dir, bool is_symlink, bool show_hidden, bool do_peek) {
    std::string kind = kind_from_name(name, is_dir);
    std::string ext = is_dir ? "" : ext_of(name);
    for (char &c : ext) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    int child_count = 0;
    std::vector<std::string> previews;
    if (is_dir && do_peek) peek_folder(full_path, show_hidden, child_count, previews);

    out += "{\"path\":"; out += jstr(full_path);
    out += ",\"name\":"; out += jstr(name);
    out += ",\"isDir\":"; out += (is_dir ? "true" : "false");
    out += ",\"isSymlink\":"; out += (is_symlink ? "true" : "false");
    out += ",\"hidden\":"; out += ((!name.empty() && name[0] == '.') ? "true" : "false");
    out += ",\"size\":"; out += std::to_string(is_dir ? 0LL : static_cast<long long>(st.st_size));
    out += ",\"mtime\":"; out += std::to_string(stat_mtime_ms(is_symlink ? lst : st));
    out += ",\"kind\":"; out += jstr(kind);
    out += ",\"ext\":"; out += jstr(ext);
    if (is_dir) {
        out += ",\"childCount\":"; out += std::to_string(child_count);
        out += ",\"previews\":[";
        for (size_t i = 0; i < previews.size(); ++i) {
            if (i) out.push_back(',');
            out += jstr(previews[i]);
        }
        out.push_back(']');
    }
    out.push_back('}');
}

static std::string serialize_item(const std::string &full_path, const std::string &name,
                                  const struct stat &lst, const struct stat &st,
                                  bool is_dir, bool is_symlink, bool show_hidden, bool do_peek) {
    std::string out;
    out.reserve(256);
    append_item_json(out, full_path, name, lst, st, is_dir, is_symlink, show_hidden, do_peek);
    return out;
}

// ── Native fast image dimensions reader (PNG / JPEG / GIF / BMP / WebP) ──
static bool read_image_dimensions(const std::string &path, int &w, int &h) {
    std::ifstream f(path, std::ios::binary);
    if (!f) return false;
    unsigned char hdr[32] = {};
    f.read(reinterpret_cast<char *>(hdr), 32);
    auto got = f.gcount();
    if (got < 10) return false;

    // PNG
    if (got >= 24 && hdr[0] == 0x89 && hdr[1] == 'P' && hdr[2] == 'N' && hdr[3] == 'G') {
        w = (hdr[16] << 24) | (hdr[17] << 16) | (hdr[18] << 8) | hdr[19];
        h = (hdr[20] << 24) | (hdr[21] << 16) | (hdr[22] << 8) | hdr[23];
        return w > 0 && h > 0;
    }
    // GIF
    if (hdr[0] == 'G' && hdr[1] == 'I' && hdr[2] == 'F') {
        w = hdr[6] | (hdr[7] << 8);
        h = hdr[8] | (hdr[9] << 8);
        return w > 0 && h > 0;
    }
    // BMP
    if (got >= 26 && hdr[0] == 'B' && hdr[1] == 'M') {
        w = hdr[18] | (hdr[19] << 8) | (hdr[20] << 16) | (hdr[21] << 24);
        h = std::abs(static_cast<int>(hdr[22] | (hdr[23] << 8) | (hdr[24] << 16) | (hdr[25] << 24)));
        return w > 0 && h > 0;
    }
    // WebP
    if (got >= 30 && std::memcmp(hdr, "RIFF", 4) == 0 && std::memcmp(hdr + 8, "WEBP", 4) == 0) {
        if (std::memcmp(hdr + 12, "VP8 ", 4) == 0 && got >= 30) {
            w = (hdr[26] | (hdr[27] << 8)) & 0x3fff;
            h = (hdr[28] | (hdr[29] << 8)) & 0x3fff;
            return w > 0 && h > 0;
        }
        if (std::memcmp(hdr + 12, "VP8L", 4) == 0 && got >= 25) {
            unsigned int b = hdr[21] | (hdr[22] << 8) | (hdr[23] << 16) | (hdr[24] << 24);
            w = static_cast<int>((b & 0x3fff) + 1);
            h = static_cast<int>(((b >> 14) & 0x3fff) + 1);
            return w > 0 && h > 0;
        }
        if (std::memcmp(hdr + 12, "VP8X", 4) == 0 && got >= 30) {
            w = 1 + (hdr[24] | (hdr[25] << 8) | (hdr[26] << 16));
            h = 1 + (hdr[27] | (hdr[28] << 8) | (hdr[29] << 16));
            return w > 0 && h > 0;
        }
    }
    // JPEG
    if (hdr[0] == 0xFF && hdr[1] == 0xD8) {
        f.seekg(2, std::ios::beg);
        unsigned char b[9];
        while (f.read(reinterpret_cast<char *>(b), 2)) {
            if (b[0] != 0xFF) break;
            unsigned char marker = b[1];
            while (marker == 0xFF && f.read(reinterpret_cast<char *>(&marker), 1)) {}
            if (marker == 0xD9 || marker == 0xDA) break;
            if (!f.read(reinterpret_cast<char *>(b), 2)) break;
            int len = (b[0] << 8) | b[1];
            if (len < 2) break;
            if ((marker >= 0xC0 && marker <= 0xC3) || (marker >= 0xC5 && marker <= 0xC7) ||
                (marker >= 0xC9 && marker <= 0xCB) || (marker >= 0xCD && marker <= 0xCF)) {
                if (f.read(reinterpret_cast<char *>(b), 5)) {
                    h = (b[1] << 8) | b[2];
                    w = (b[3] << 8) | b[4];
                    return w > 0 && h > 0;
                }
                break;
            }
            f.seekg(len - 2, std::ios::cur);
        }
    }
    return false;
}

// ── Commands ─────────────────────────────────────────────────────────────

static int cmd_list(const std::string &raw_path, bool show_hidden) {
    std::string path = expand_path(raw_path);
    struct stat dst {};
    if (stat(path.c_str(), &dst) != 0 || !S_ISDIR(dst.st_mode)) {
        std::cout << "{\"ok\":false,\"error\":" << jstr("Directory not readable: " + path) << "}\n";
        return 1;
    }
    DIR *d = opendir(path.c_str());
    if (!d) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(std::string("opendir failed: ") + std::strerror(errno)) << "}\n";
        return 1;
    }

    struct statvfs vfs {};
    unsigned long long total_b = 0, free_b = 0;
    if (statvfs(path.c_str(), &vfs) == 0) {
        total_b = static_cast<unsigned long long>(vfs.f_blocks) * vfs.f_frsize;
        free_b  = static_cast<unsigned long long>(vfs.f_bavail) * vfs.f_frsize;
    }

    std::vector<std::string> entries;
    entries.reserve(128);
    struct dirent *ent;
    while ((ent = readdir(d)) != nullptr) {
        const char *nm = ent->d_name;
        if (nm[0] == '.' && (nm[1] == '\0' || (nm[1] == '.' && nm[2] == '\0'))) continue;
        if (!show_hidden && nm[0] == '.') continue;
        std::string name(nm);
        std::string full = (path == "/" ? "" : path) + "/" + name;
        struct stat lst {}, st {};
        if (lstat(full.c_str(), &lst) != 0) continue;
        bool is_sym = S_ISLNK(lst.st_mode);
        bool stat_ok = is_sym ? (stat(full.c_str(), &st) == 0) : (st = lst, true);
        bool is_dir = stat_ok && S_ISDIR(st.st_mode);
        entries.push_back(serialize_item(full, name, lst, stat_ok ? st : lst, is_dir, is_sym, show_hidden, true));
    }
    closedir(d);

    std::string base = path == "/" ? "/" : fs::path(path).filename().string();
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"dir\":{"
              << "\"path\":" << jstr(path)
              << ",\"name\":" << jstr(base)
              << ",\"mtime\":" << stat_mtime_ms(dst)
              << ",\"totalBytes\":" << total_b
              << ",\"freeBytes\":" << free_b
              << "},\"items\":[";
    for (size_t i = 0; i < entries.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << entries[i];
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_search(const std::string &raw_root, const std::string &query, bool show_hidden, int limit) {
    std::string root = expand_path(raw_root);
    std::string q = to_lower(query);
    if (q.empty()) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[]}\n";
        return 0;
    }
    auto t0 = std::chrono::steady_clock::now();
    std::vector<std::string> items;
    std::vector<std::string> stack = {root};
    int visited = 0;

    while (!stack.empty() && static_cast<int>(items.size()) < limit) {
        if (++visited % 256 == 0) {
            auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t0).count();
            if (ms > 4500) break;
        }
        std::string cur = std::move(stack.back());
        stack.pop_back();
        DIR *d = opendir(cur.c_str());
        if (!d) continue;
        struct dirent *ent;
        while ((ent = readdir(d)) != nullptr) {
            const char *nm = ent->d_name;
            if (nm[0] == '.' && (nm[1] == '\0' || (nm[1] == '.' && nm[2] == '\0'))) continue;
            if (!show_hidden && nm[0] == '.') continue;
            std::string name(nm);
            if (name == ".git" || name == "node_modules" || name == "__pycache__") continue;
            std::string full = (cur == "/" ? "" : cur) + "/" + name;
            struct stat lst {};
            if (lstat(full.c_str(), &lst) != 0) continue;
            bool is_sym = S_ISLNK(lst.st_mode);
            bool is_dir = S_ISDIR(lst.st_mode);
            if (to_lower(name).find(q) != std::string::npos) {
                items.push_back(serialize_item(full, name, lst, lst, is_dir, is_sym, show_hidden, false));
                if (static_cast<int>(items.size()) >= limit) break;
            }
            if (is_dir && !is_sym) stack.push_back(std::move(full));
        }
        closedir(d);
    }

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    for (size_t i = 0; i < items.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << items[i];
    }
    std::cout << "]}\n";
    return 0;
}

static std::string trash_base_dir() {
    const char *xdg = std::getenv("XDG_DATA_HOME");
    std::string base = (xdg && *xdg) ? std::string(xdg) : (home_dir() + "/.local/share");
    return base + "/Trash";
}

static int cmd_trash_list() {
    std::string base = trash_base_dir();
    std::string info_dir = base + "/info";
    std::string files_dir = base + "/files";
    DIR *d = opendir(info_dir.c_str());
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    bool first = true;
    if (d) {
        struct dirent *ent;
        while ((ent = readdir(d)) != nullptr) {
            std::string nm(ent->d_name);
            const std::string suffix = ".trashinfo";
            if (nm.size() <= suffix.size() || nm.compare(nm.size() - suffix.size(), suffix.size(), suffix) != 0)
                continue;
            std::string trash_name = nm.substr(0, nm.size() - suffix.size());
            std::string orig_path, del_date;
            std::ifstream in(info_dir + "/" + nm);
            std::string line;
            while (std::getline(in, line)) {
                if (line.rfind("Path=", 0) == 0) orig_path = url_decode(line.substr(5));
                else if (line.rfind("DeletionDate=", 0) == 0) del_date = line.substr(13);
            }
            std::string file_path = files_dir + "/" + trash_name;
            struct stat lst {};
            if (lstat(file_path.c_str(), &lst) != 0) continue;
            bool is_dir = S_ISDIR(lst.st_mode);
            std::string disp_name = orig_path.empty() ? trash_name : fs::path(orig_path).filename().string();
            std::string orig_dir = orig_path.empty() ? "" : fs::path(orig_path).parent_path().string();
            std::string kind = kind_from_name(disp_name, is_dir);
            std::string ext = is_dir ? "" : ext_of(disp_name);
            for (char &c : ext) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));

            if (!first) std::cout << ",";
            first = false;
            std::cout << "{"
                      << "\"trashName\":" << jstr(trash_name)
                      << ",\"path\":" << jstr(file_path)
                      << ",\"name\":" << jstr(disp_name)
                      << ",\"origPath\":" << jstr(orig_path)
                      << ",\"origDir\":" << jstr(orig_dir)
                      << ",\"deletedAt\":" << jstr(del_date)
                      << ",\"isDir\":" << (is_dir ? "true" : "false")
                      << ",\"size\":" << (is_dir ? 0LL : static_cast<long long>(lst.st_size))
                      << ",\"mtime\":" << stat_mtime_ms(lst)
                      << ",\"kind\":" << jstr(kind)
                      << ",\"ext\":" << jstr(ext)
                      << "}";
        }
        closedir(d);
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_trash(const std::string &paths_json) {
    auto paths = parse_json_string_array(paths_json);
    if (paths.empty()) {
        std::cout << "{\"ok\":true,\"count\":0}\n";
        return 0;
    }
    std::vector<std::string> args = {"gio", "trash"};
    for (const auto &p : paths) args.push_back(expand_path(p));
    std::string out;
    int rc = run_cmd(args, out);
    if (rc == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"count\":" << paths.size() << "}\n";
        return 0;
    }
    std::cout << "{\"ok\":false,\"error\":\"gio trash failed\"}\n";
    return 1;
}

static int cmd_trash_restore(const std::string &names_json) {
    auto names = parse_json_string_array(names_json);
    std::string base = trash_base_dir();
    int restored = 0;
    for (const auto &tn : names) {
        if (tn.find('/') != std::string::npos || tn == "." || tn == "..") continue;
        std::string info_p = base + "/info/" + tn + ".trashinfo";
        std::string file_p = base + "/files/" + tn;
        std::ifstream in(info_p);
        std::string line, orig;
        while (std::getline(in, line)) {
            if (line.rfind("Path=", 0) == 0) orig = url_decode(line.substr(5));
        }
        if (orig.empty()) orig = home_dir() + "/" + tn;
        if (!orig.empty() && orig[0] != '/') orig = home_dir() + "/" + orig;
        std::error_code ec;
        fs::create_directories(fs::path(orig).parent_path(), ec);
        std::string dest = orig;
        if (fs::exists(dest, ec)) {
            fs::path p(orig);
            dest = (p.parent_path() / (p.stem().string() + " (restored)" + p.extension().string())).string();
        }
        fs::rename(file_p, dest, ec);
        if (!ec) {
            fs::remove(info_p, ec);
            ++restored;
        }
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"restored\":" << restored << "}\n";
    return 0;
}

static int cmd_trash_delete(const std::string &names_json) {
    auto names = parse_json_string_array(names_json);
    std::string base = trash_base_dir();
    int deleted = 0;
    for (const auto &tn : names) {
        if (tn.find('/') != std::string::npos || tn == "." || tn == "..") continue;
        std::error_code ec;
        fs::remove_all(base + "/files/" + tn, ec);
        fs::remove(base + "/info/" + tn + ".trashinfo", ec);
        ++deleted;
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"deleted\":" << deleted << "}\n";
    return 0;
}

static int cmd_trash_empty() {
    std::string out;
    if (run_cmd({"gio", "trash", "--empty"}, out) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    std::string base = trash_base_dir();
    std::error_code ec;
    for (auto &sub : {"/files", "/info"}) {
        if (fs::exists(base + sub, ec)) {
            for (const auto &entry : fs::directory_iterator(base + sub, ec)) {
                fs::remove_all(entry.path(), ec);
            }
        }
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
    return 0;
}

static int cmd_recent(int limit) {
    const char *xdg = std::getenv("XDG_DATA_HOME");
    std::string xbel = ((xdg && *xdg) ? std::string(xdg) : (home_dir() + "/.local/share")) + "/recently-used.xbel";
    std::ifstream in(xbel);
    struct Rec { std::string path; std::string mod; };
    std::vector<Rec> recs;
    if (in) {
        std::string content((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
        size_t pos = 0;
        while ((pos = content.find("<bookmark ", pos)) != std::string::npos) {
            size_t end = content.find('>', pos);
            if (end == std::string::npos) break;
            std::string tag = content.substr(pos, end - pos);
            pos = end + 1;
            auto href_p = tag.find("href=\"file://");
            if (href_p == std::string::npos) continue;
            href_p += 13;
            auto href_e = tag.find('"', href_p);
            if (href_e == std::string::npos) continue;
            std::string path = url_decode(tag.substr(href_p, href_e - href_p));
            std::string mod;
            auto mod_p = tag.find("modified=\"");
            if (mod_p != std::string::npos) {
                mod_p += 10;
                auto mod_e = tag.find('"', mod_p);
                if (mod_e != std::string::npos) mod = tag.substr(mod_p, mod_e - mod_p);
            }
            recs.push_back({std::move(path), std::move(mod)});
        }
    }
    std::sort(recs.begin(), recs.end(), [](const Rec &a, const Rec &b) { return a.mod > b.mod; });

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    bool first = true;
    int count = 0;
    std::unordered_set<std::string> seen;
    for (const auto &r : recs) {
        if (count >= limit) break;
        if (!seen.insert(r.path).second) continue;
        struct stat st {};
        if (stat(r.path.c_str(), &st) != 0 || S_ISDIR(st.st_mode)) continue;
        std::string name = fs::path(r.path).filename().string();
        if (!first) std::cout << ",";
        first = false;
        std::cout << serialize_item(r.path, name, st, st, false, false, true, false);
        ++count;
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_mkdir(const std::string &raw_parent, const std::string &raw_name) {
    std::string parent = expand_path(raw_parent);
    std::string base = raw_name.empty() ? "New folder" : raw_name;
    if (base.find('/') != std::string::npos || base == "." || base == "..") {
        std::cout << "{\"ok\":false,\"error\":\"Invalid folder name\"}\n";
        return 1;
    }
    std::error_code ec;
    std::string name = base;
    std::string full = parent + "/" + name;
    for (int i = 2; fs::exists(full, ec); ++i) {
        name = base + " " + std::to_string(i);
        full = parent + "/" + name;
    }
    if (!fs::create_directory(full, ec)) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(ec.message()) << "}\n";
        return 1;
    }
    struct stat st {};
    stat(full.c_str(), &st);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"item\":"
              << serialize_item(full, name, st, st, true, false, false, false) << "}\n";
    return 0;
}

static int cmd_touch(const std::string &raw_parent, const std::string &raw_name) {
    std::string parent = expand_path(raw_parent);
    std::string base = raw_name.empty() ? "New document.txt" : raw_name;
    if (base.find('/') != std::string::npos || base == "." || base == "..") {
        std::cout << "{\"ok\":false,\"error\":\"Invalid file name\"}\n";
        return 1;
    }
    std::error_code ec;
    fs::path bp(base);
    std::string name = base;
    std::string full = parent + "/" + name;
    for (int i = 2; fs::exists(full, ec); ++i) {
        name = bp.stem().string() + " " + std::to_string(i) + bp.extension().string();
        full = parent + "/" + name;
    }
    std::ofstream out(full, std::ios::binary);
    if (!out) {
        std::cout << "{\"ok\":false,\"error\":\"Failed to create file\"}\n";
        return 1;
    }
    out.close();
    struct stat st {};
    stat(full.c_str(), &st);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"item\":"
              << serialize_item(full, name, st, st, false, false, false, false) << "}\n";
    return 0;
}

static int cmd_rename(const std::string &raw_path, const std::string &new_name) {
    std::string path = expand_path(raw_path);
    if (new_name.empty() || new_name.find('/') != std::string::npos || new_name == "." || new_name == "..") {
        std::cout << "{\"ok\":false,\"error\":\"Invalid name\"}\n";
        return 1;
    }
    fs::path p(path);
    fs::path dst = p.parent_path() / new_name;
    std::error_code ec;
    if (dst != p && fs::exists(dst, ec)) {
        std::cout << "{\"ok\":false,\"error\":\"An item with that name already exists\"}\n";
        return 1;
    }
    fs::rename(p, dst, ec);
    if (ec) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(ec.message()) << "}\n";
        return 1;
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"oldPath\":" << jstr(path)
              << ",\"newPath\":" << jstr(dst.string()) << ",\"name\":" << jstr(new_name) << "}\n";
    return 0;
}

static int cmd_meta(const std::string &raw_path) {
    std::string path = expand_path(raw_path);
    struct stat lst {}, st {};
    if (lstat(path.c_str(), &lst) != 0) {
        std::cout << "{\"ok\":false,\"error\":\"Path not found\"}\n";
        return 1;
    }
    bool is_sym = S_ISLNK(lst.st_mode);
    bool ok_st = is_sym ? (stat(path.c_str(), &st) == 0) : (st = lst, true);
    bool is_dir = ok_st && S_ISDIR(st.st_mode);
    std::string name = fs::path(path).filename().string();
    std::string kind = kind_from_name(name, is_dir);

    struct passwd *pw = getpwuid(st.st_uid);
    std::string owner = pw ? pw->pw_name : std::to_string(st.st_uid);
    char mode_buf[12];
    std::snprintf(mode_buf, sizeof(mode_buf), "%04o", st.st_mode & 07777);

    std::string extra = "{";
    bool first_m = true;
    auto add_meta = [&](const std::string &k, const std::string &v) {
        if (v.empty()) return;
        if (!first_m) extra += ",";
        first_m = false;
        extra += jstr(k) + ":" + jstr(v);
    };

    if (kind == "image") {
        int w = 0, h = 0;
        if (read_image_dimensions(path, w, h)) {
            add_meta("Dimensions", std::to_string(w) + " × " + std::to_string(h));
        }
    } else if (kind == "video" || kind == "audio") {
        std::string out;
        if (run_cmd({"timeout", "4", "ffprobe", "-v", "error", "-show_entries",
                     "format=duration:stream=width,height", "-of", "default=noprint_wrappers=1", path}, out) == 0) {
            std::istringstream iss(out);
            std::string line;
            int vw = 0, vh = 0;
            double dur = 0;
            while (std::getline(iss, line)) {
                if (line.rfind("width=", 0) == 0) vw = std::atoi(line.substr(6).c_str());
                else if (line.rfind("height=", 0) == 0) vh = std::atoi(line.substr(7).c_str());
                else if (line.rfind("duration=", 0) == 0) dur = std::atof(line.substr(9).c_str());
            }
            if (dur > 0) {
                int sec = static_cast<int>(dur + 0.5);
                int hh = sec / 3600, mm = (sec % 3600) / 60, ss = sec % 60;
                char dbuf[32];
                if (hh > 0) std::snprintf(dbuf, sizeof(dbuf), "%d:%02d:%02d", hh, mm, ss);
                else std::snprintf(dbuf, sizeof(dbuf), "%02d:%02d", mm, ss);
                add_meta("Duration", dbuf);
            }
            if (vw > 0 && vh > 0) add_meta("Resolution", std::to_string(vw) + " × " + std::to_string(vh));
        }
    } else if (kind == "pdf") {
        std::string out;
        if (run_cmd({"timeout", "3", "pdfinfo", path}, out) == 0) {
            std::istringstream iss(out);
            std::string line;
            while (std::getline(iss, line)) {
                if (line.rfind("Pages:", 0) == 0) {
                    std::string p = line.substr(6);
                    p.erase(0, p.find_first_not_of(" \t"));
                    add_meta("Pages", p);
                    break;
                }
            }
        }
    }
    extra += "}";

    std::cout << "{\"ok\":true,\"backend\":\"cpp\""
              << ",\"path\":" << jstr(path)
              << ",\"size\":" << static_cast<long long>(st.st_size)
              << ",\"mtime\":" << stat_mtime_ms(st)
              << ",\"mode\":" << jstr(mode_buf)
              << ",\"owner\":" << jstr(owner)
              << ",\"meta\":" << extra
              << "}\n";
    return 0;
}

static int cmd_du(const std::string &raw_path, int limit) {
    std::string path = expand_path(raw_path);
    std::string out;
    int rc = run_cmd({"timeout", "5", "du", "-B1", "--max-depth=1", "--one-file-system", path}, out);
    if (rc != 0 && out.empty()) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[]}\n";
        return 0;
    }
    struct Row { std::string path; long long size; };
    std::vector<Row> rows;
    std::istringstream iss(out);
    std::string line;
    while (std::getline(iss, line)) {
        auto tab = line.find('\t');
        if (tab == std::string::npos) continue;
        long long sz = std::atoll(line.substr(0, tab).c_str());
        std::string p = line.substr(tab + 1);
        while (p.size() > 1 && p.back() == '/') p.pop_back();
        if (p == path) continue;
        rows.push_back({std::move(p), sz});
    }
    std::sort(rows.begin(), rows.end(), [](const Row &a, const Row &b) { return a.size > b.size; });
    if (static_cast<int>(rows.size()) > limit) rows.resize(limit);

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    for (size_t i = 0; i < rows.size(); ++i) {
        if (i) std::cout << ",";
        struct stat st {};
        bool is_dir = (stat(rows[i].path.c_str(), &st) == 0 && S_ISDIR(st.st_mode));
        std::string name = fs::path(rows[i].path).filename().string();
        std::cout << "{\"path\":" << jstr(rows[i].path)
                  << ",\"name\":" << jstr(name)
                  << ",\"size\":" << rows[i].size
                  << ",\"isDir\":" << (is_dir ? "true" : "false")
                  << ",\"kind\":" << jstr(kind_from_name(name, is_dir)) << "}";
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_roots() {
    // Parse /proc/mounts for real mounted local/network/fuse filesystems (zero subprocess cost, <1 ms).
    std::ifstream in("/proc/mounts");
    struct Mount { std::string dev, mount, fs, type, label, icon; unsigned long long total, used, free; bool removable; };
    std::vector<Mount> mounts;
    std::unordered_set<std::string> seen_mounts;
    static const std::unordered_set<std::string> real_fs = {
        "ext4","ext3","ext2","btrfs","xfs","zfs","ntfs","ntfs3","fuseblk","vfat","exfat","fat32","f2fs",
        "cifs","smb3","nfs","nfs4","fuse.sshfs","fuse.rclone","fuse.gvfsd-fuse"
    };

    std::string line;
    while (std::getline(in, line)) {
        std::istringstream iss(line);
        std::string dev, mnt, fstype;
        if (!(iss >> dev >> mnt >> fstype)) continue;
        // Unescape \040 spaces in /proc/mounts
        for (size_t pos = 0; (pos = mnt.find("\\040", pos)) != std::string::npos; )
            mnt.replace(pos, 4, " ");
        if (!real_fs.count(fstype)) continue;
        if (mnt.rfind("/boot", 0) == 0 || mnt.rfind("/snap", 0) == 0 || mnt.rfind("/var/", 0) == 0 ||
            mnt.rfind("/home", 0) == 0 || mnt.rfind("/nix", 0) == 0 || mnt.rfind("/tmp", 0) == 0) {
            if (mnt != "/") continue;
        }
        if (!seen_mounts.insert(mnt).second) continue;

        struct statvfs vfs {};
        if (statvfs(mnt.c_str(), &vfs) != 0) continue;
        unsigned long long total = static_cast<unsigned long long>(vfs.f_blocks) * vfs.f_frsize;
        unsigned long long free_b = static_cast<unsigned long long>(vfs.f_bavail) * vfs.f_frsize;
        if (total == 0) continue;
        unsigned long long used = total > free_b ? (total - free_b) : 0;

        std::string type = "disk";
        std::string icon = "hard_drive_2";
        bool removable = false;
        if (fstype == "cifs" || fstype == "smb3" || fstype == "nfs" || fstype == "nfs4" || fstype == "fuse.sshfs") {
            type = "network"; icon = "lan";
        } else if (fstype == "fuse.rclone") {
            type = "cloud"; icon = "cloud";
        } else if (mnt.rfind("/run/media/", 0) == 0 || mnt.rfind("/media/", 0) == 0) {
            type = "external"; icon = "usb"; removable = true;
        } else if (mnt != "/") {
            icon = "hard_drive";
        }

        std::string label = (mnt == "/") ? "System" : fs::path(mnt).filename().string();
        mounts.push_back({dev, mnt, fstype, type, label, icon, total, used, free_b, removable});
    }

    // Also inspect GVFS mounts (/run/user/$UID/gvfs) for MTP phones / SMB / SFTP / Google Drive
    std::string gvfs_dir = "/run/user/" + std::to_string(getuid()) + "/gvfs";
    DIR *gd = opendir(gvfs_dir.c_str());
    if (gd) {
        struct dirent *ent;
        while ((ent = readdir(gd)) != nullptr) {
            if (ent->d_name[0] == '.') continue;
            std::string nm(ent->d_name);
            std::string mnt = gvfs_dir + "/" + nm;
            if (!seen_mounts.insert(mnt).second) continue;
            struct statvfs vfs {};
            unsigned long long total = 0, free_b = 0, used = 0;
            if (statvfs(mnt.c_str(), &vfs) == 0) {
                total = static_cast<unsigned long long>(vfs.f_blocks) * vfs.f_frsize;
                free_b = static_cast<unsigned long long>(vfs.f_bavail) * vfs.f_frsize;
                used = total > free_b ? (total - free_b) : 0;
            }
            std::string type = "network", icon = "lan", fs_label = "GVFS";
            bool rem = false;
            if (nm.rfind("mtp:", 0) == 0) { type = "phone"; icon = "smartphone"; fs_label = "MTP"; rem = true; }
            else if (nm.rfind("google-drive:", 0) == 0) { type = "cloud"; icon = "cloud"; fs_label = "Cloud"; }
            else if (nm.rfind("smb-share:", 0) == 0) { fs_label = "SMB"; }
            else if (nm.rfind("sftp:", 0) == 0) { fs_label = "SFTP"; }
            mounts.push_back({nm, mnt, fs_label, type, nm, icon, total, used, free_b, rem});
        }
        closedir(gd);
    }

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"roots\":[";
    for (size_t i = 0; i < mounts.size(); ++i) {
        const auto &m = mounts[i];
        if (i) std::cout << ",";
        std::cout << "{"
                  << "\"id\":" << jstr(m.mount)
                  << ",\"type\":" << jstr(m.type)
                  << ",\"label\":" << jstr(m.label)
                  << ",\"model\":" << jstr(m.dev)
                  << ",\"icon\":" << jstr(m.icon)
                  << ",\"total\":" << m.total
                  << ",\"used\":" << m.used
                  << ",\"free\":" << m.free
                  << ",\"fs\":" << jstr(m.fs)
                  << ",\"mount\":" << jstr(m.mount)
                  << ",\"removable\":" << (m.removable ? "true" : "false")
                  << "}";
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_eject(const std::string &mount) {
    std::string out;
    if (run_cmd({"gio", "mount", "-u", mount}, out) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    if (run_cmd({"udisksctl", "unmount", "-b", mount}, out) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    std::cout << "{\"ok\":false,\"error\":\"Failed to eject mount\"}\n";
    return 1;
}

static int cmd_compress(const std::string &paths_json, const std::string &dest) {
    auto paths = parse_json_string_array(paths_json);
    if (paths.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"No paths provided\"}\n";
        return 1;
    }
    std::string out_path = expand_path(dest);
    std::vector<std::string> args = {"zip", "-r", "-q", out_path};
    for (const auto &p : paths) args.push_back(expand_path(p));
    std::string out;
    if (run_cmd(args, out) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"dest\":" << jstr(out_path) << "}\n";
        return 0;
    }
    std::cout << "{\"ok\":false,\"error\":\"zip failed\"}\n";
    return 1;
}

static fs::path unique_dest_path(const fs::path &dest_dir, const std::string &name) {
    fs::path candidate = dest_dir / name;
    if (!fs::exists(candidate)) return candidate;
    fs::path p(name);
    std::string stem = p.stem().string();
    std::string ext = p.extension().string();
    if (stem.empty()) { stem = name; ext = ""; }
    for (int i = 2; i < 10000; ++i) {
        fs::path next = dest_dir / (stem + " (" + std::to_string(i) + ")" + ext);
        if (!fs::exists(next)) return next;
    }
    return dest_dir / (stem + "-" + std::to_string(std::time(nullptr)) + ext);
}

static int cmd_transfer_op(const std::string &paths_json, const std::string &raw_dest, bool is_copy) {
    auto paths = parse_json_string_array(paths_json);
    if (paths.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"No paths provided\"}\n";
        return 1;
    }
    std::error_code ec;
    fs::path dest_dir(expand_path(raw_dest));
    if (!fs::is_directory(dest_dir, ec)) {
        std::cout << "{\"ok\":false,\"error\":\"Destination is not a folder\"}\n";
        return 1;
    }
    std::string dest_canon = fs::weakly_canonical(dest_dir, ec).string();
    int done_count = 0;
    std::string last_err;
    std::vector<std::string> dest_paths;
    for (const auto &raw_p : paths) {
        fs::path src(expand_path(raw_p));
        if (!fs::exists(src, ec)) { last_err = "Source does not exist"; continue; }
        std::string src_canon = fs::weakly_canonical(src, ec).string();
        if (!is_copy && src.parent_path() == dest_dir) continue;
        if (fs::is_directory(src, ec) && (dest_canon == src_canon || dest_canon.rfind(src_canon + "/", 0) == 0)) {
            last_err = "Cannot move or copy a folder into itself";
            continue;
        }
        fs::path target = unique_dest_path(dest_dir, src.filename().string());
        ec.clear();
        if (is_copy) {
            if (fs::is_directory(src, ec))
                fs::copy(src, target, fs::copy_options::recursive | fs::copy_options::copy_symlinks, ec);
            else
                fs::copy_file(src, target, fs::copy_options::none, ec);
        } else {
            fs::rename(src, target, ec);
            if (ec) {
                ec.clear();
                if (fs::is_directory(src, ec))
                    fs::copy(src, target, fs::copy_options::recursive | fs::copy_options::copy_symlinks, ec);
                else
                    fs::copy_file(src, target, fs::copy_options::none, ec);
                if (!ec) fs::remove_all(src, ec);
            }
        }
        if (ec) last_err = ec.message();
        else { done_count++; dest_paths.push_back(target.string()); }
    }
    if (done_count == 0 && !last_err.empty()) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(last_err) << "}\n";
        return 1;
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"count\":" << done_count << ",\"dest\":" << jstr(dest_dir.string()) << ",\"destPaths\":[";
    for (size_t i = 0; i < dest_paths.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << jstr(dest_paths[i]);
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_extract(const std::string &raw_path, const std::string &raw_dest) {
    std::string path = expand_path(raw_path);
    std::string dest = expand_path(raw_dest);
    std::error_code ec;
    fs::create_directories(dest, ec);
    std::string e = to_lower(ext_of(path));
    std::string out;
    int rc = -1;
    if (e == "zip") rc = run_cmd({"unzip", "-q", "-o", path, "-d", dest}, out);
    else rc = run_cmd({"tar", "-xf", path, "-C", dest}, out);
    if (rc == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"dest\":" << jstr(dest) << "}\n";
        return 0;
    }
    std::cout << "{\"ok\":false,\"error\":\"Extraction failed\"}\n";
    return 1;
}

int main(int argc, char **argv) {
    std::ios::sync_with_stdio(false);
    if (argc < 2) {
        std::cout << "{\"ok\":false,\"error\":\"Missing command\"}\n";
        return 1;
    }
    std::string cmd = argv[1];
    auto arg_val = [&](const std::string &flag, const std::string &def = "") -> std::string {
        for (int i = 2; i + 1 < argc; ++i) {
            if (flag == argv[i]) return argv[i + 1];
        }
        return def;
    };

    if (cmd == "ping") {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"version\":1}\n";
        return 0;
    }
    if (cmd == "list") {
        return cmd_list(arg_val("--path", home_dir()), arg_val("--hidden", "0") == "1");
    }
    if (cmd == "search") {
        return cmd_search(arg_val("--root", home_dir()), arg_val("--query", ""),
                          arg_val("--hidden", "0") == "1", std::atoi(arg_val("--limit", "200").c_str()));
    }
    if (cmd == "roots") return cmd_roots();
    if (cmd == "trash-list") return cmd_trash_list();
    if (cmd == "trash") return cmd_trash(arg_val("--paths-json", "[]"));
    if (cmd == "trash-restore") return cmd_trash_restore(arg_val("--names-json", "[]"));
    if (cmd == "trash-delete") return cmd_trash_delete(arg_val("--names-json", "[]"));
    if (cmd == "trash-empty") return cmd_trash_empty();
    if (cmd == "recent") return cmd_recent(std::atoi(arg_val("--limit", "36").c_str()));
    if (cmd == "mkdir") return cmd_mkdir(arg_val("--parent", home_dir()), arg_val("--name", ""));
    if (cmd == "touch") return cmd_touch(arg_val("--parent", home_dir()), arg_val("--name", "New document.txt"));
    if (cmd == "rename") return cmd_rename(arg_val("--path", ""), arg_val("--name", ""));
    if (cmd == "meta") return cmd_meta(arg_val("--path", ""));
    if (cmd == "du") return cmd_du(arg_val("--path", home_dir()), std::atoi(arg_val("--limit", "6").c_str()));
    if (cmd == "eject") return cmd_eject(arg_val("--mount", ""));
    if (cmd == "compress") return cmd_compress(arg_val("--paths-json", "[]"), arg_val("--dest", ""));
    if (cmd == "extract") return cmd_extract(arg_val("--path", ""), arg_val("--dest", ""));
    if (cmd == "move") return cmd_transfer_op(arg_val("--paths-json", "[]"), arg_val("--dest", ""), false);
    if (cmd == "copy") return cmd_transfer_op(arg_val("--paths-json", "[]"), arg_val("--dest", ""), true);

    std::cout << "{\"ok\":false,\"error\":" << jstr("Unknown command: " + cmd) << "}\n";
    return 1;
}
