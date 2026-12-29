// Native C++17 filesystem helper for the standalone ii File Manager app.
// Pure standard C++17 + POSIX (zero external library dependencies: builds cleanly on
// Arch, Fedora, and derivatives with only g++ or clang++).
//
// Commands (JSON stdout, exit 0 on ok / 1 on error):
//   ping
//   list          --path <dir> [--hidden 0|1] [--stream 1 [--snapshot 1]] [--rev <rev>]
//                 --stream prints {"partial":true,…} lines while a slow folder loads; the
//                 last line is always the whole answer. --rev is the `rev` the caller
//                 already shows: the same content answers {"unchanged":true} with no items.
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
//   git-status    --path <dir>
//   eject         --mount <mountPoint>
//   compress      --paths-json <json> --dest <archivePath>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <deque>
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <grp.h>
#include <iomanip>
#include <mutex>
#include <poll.h>
#include <thread>
#include <iostream>
#include <map>
#include <memory>
#include <pwd.h>
#include <sstream>
#include <string>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/wait.h>
#include <unistd.h>
#include <unordered_set>
#include <vector>
#include <unordered_map>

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
    std::string low = to_lower(name);
    std::string e = to_lower(ext_of(name));

    static const std::unordered_set<std::string> md_ext  = {"md","mdx"};
    static const std::unordered_set<std::string> rom_ext = {"nsp","xci","rvz","gcm","chd","cso","gba","gb","gbc","sfc","smc","z64","nds"};
    static const std::unordered_set<std::string> vec_ext = {"svg","eps","ai"};
    static const std::unordered_set<std::string> fnt_ext = {"ttf","otf","woff","woff2"};
    static const std::unordered_set<std::string> mdl_ext = {"obj","glb","gltf","fbx","stl","dae","3ds","3mf"};
    static const std::unordered_set<std::string> ebk_ext = {"epub","mobi","azw3","cbz","cbr"};
    static const std::unordered_set<std::string> db_ext  = {"db","sqlite","sqlite3","sqlitedb","mdb"};
    static const std::unordered_set<std::string> key_ext = {"pem","key","pub","crt","cer","p12","gpg","asc"};
    static const std::unordered_set<std::string> sub_ext = {"srt","vtt","ass","ssa","sub"};
    static const std::unordered_set<std::string> cod_names = {
        "dockerfile","docker-compose.yml","makefile","cmakelists.txt",
        "package.json","build.gradle.kts",".gitignore","nginx.conf","tailwind.config.js"
    };
    static const std::unordered_set<std::string> img = {
        "jpg","jpeg","png","webp","gif","bmp","heic","heif","avif","raw","cr3","nef","arw","dng","tiff","tif","ico"
    };
    static const std::unordered_set<std::string> vid = {"mp4","mov","mkv","webm","avi","m4v","flv","wmv","ogv","3gp"};
    static const std::unordered_set<std::string> aud = {"mp3","flac","wav","ogg","m4a","opus","aac","wma","aiff"};
    static const std::unordered_set<std::string> doc = {"docx","odt","doc","rtf"};
    static const std::unordered_set<std::string> sht = {"xlsx","ods","csv","tsv","xls"};
    static const std::unordered_set<std::string> sld = {"pptx","odp","ppt"};
    static const std::unordered_set<std::string> cod = {
        "ts","tsx","js","jsx","mjs","cjs","json","py","pyw","ipynb","rs","qml","sh","bash","zsh","fish",
        "css","scss","sass","html","htm","xml","yaml","yml","toml","conf","ini","lua","c","cc","cpp","cxx","h","hpp",
        "go","java","kt","kts","swift","rb","php","cs","dart","sql","r","zig","hs","ex","exs","erl","scala",
        "vue","svelte","astro","jl","pl","f90","nim","ml","clj","sol","wat","wasm","graphql","gql","tf","tex",
        "cmake","nix"
    };
    static const std::unordered_set<std::string> arc = {"zip","tar","gz","tgz","bz2","xz","7z","rar","zst","lz4",
        "tbz","tbz2","txz","tzst","tlz","lzma","lz","z","cab","lzh","lha"};
    static const std::unordered_set<std::string> app = {"deb","exe","appimage","flatpak","desktop","apk","rpm","msi","dmg","pkg"};
    static const std::unordered_set<std::string> des = {"fig","sketch","psd","blend","kra","xcf","indd","afdesign","afphoto"};
    static const std::unordered_set<std::string> iso = {"iso","img","qcow2","vdi","vmdk"};

    if (md_ext.count(e))  return "markdown";
    if (rom_ext.count(e)) return "rom";
    if (vec_ext.count(e)) return "vector";
    if (fnt_ext.count(e)) return "font";
    if (mdl_ext.count(e)) return "model";
    if (ebk_ext.count(e)) return "ebook";
    if (e == "ics")       return "calendar";
    if (e == "vcf")       return "contact";
    if (db_ext.count(e))  return "database";
    if (e == "log")       return "log";
    if (key_ext.count(e)) return "key";
    if (sub_ext.count(e)) return "subtitle";
    if (cod_names.count(low) || cod.count(e)) return "code";
    if (img.count(e))     return "image";
    if (vid.count(e))     return "video";
    if (aud.count(e))     return "audio";
    if (e == "pdf")       return "pdf";
    if (doc.count(e))     return "doc";
    if (sht.count(e))     return "sheet";
    if (sld.count(e))     return "slides";
    if (arc.count(e))     return "archive";
    if (app.count(e))     return "app";
    if (des.count(e))     return "design";
    if (iso.count(e))     return "iso";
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

// Extended subprocess runner supporting optional working directory, stdout-to-file redirection, and stderr capture.
static int run_cmd_ex(const std::vector<std::string> &args, const std::string &cwd,
                      std::string &stdout_out, std::string &stderr_out,
                      const std::string &out_file = "", size_t max_bytes = 2 * 1024 * 1024) {
    int outpipe[2] = {-1, -1};
    int errpipe[2] = {-1, -1};
    if (out_file.empty() && pipe(outpipe) != 0) return -1;
    if (pipe(errpipe) != 0) {
        if (outpipe[0] >= 0) close(outpipe[0]);
        if (outpipe[1] >= 0) close(outpipe[1]);
        return -1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        if (outpipe[0] >= 0) close(outpipe[0]);
        if (outpipe[1] >= 0) close(outpipe[1]);
        close(errpipe[0]);
        close(errpipe[1]);
        return -1;
    }
    if (pid == 0) {
        if (!cwd.empty() && chdir(cwd.c_str()) != 0) _exit(126);
        if (!out_file.empty()) {
            int fd = open(out_file.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd < 0) _exit(126);
            dup2(fd, STDOUT_FILENO);
            close(fd);
        } else {
            close(outpipe[0]);
            dup2(outpipe[1], STDOUT_FILENO);
            close(outpipe[1]);
        }
        close(errpipe[0]);
        dup2(errpipe[1], STDERR_FILENO);
        close(errpipe[1]);
        std::vector<char *> argv;
        argv.reserve(args.size() + 1);
        for (const auto &a : args) argv.push_back(const_cast<char *>(a.c_str()));
        argv.push_back(nullptr);
        execvp(argv[0], argv.data());
        _exit(127);
    }
    if (outpipe[1] >= 0) close(outpipe[1]);
    close(errpipe[1]);
    stdout_out.clear();
    stderr_out.clear();
    // Both pipes at once: a tool that fills the one nobody reads would block forever.
    char buf[8192];
    struct pollfd fds[2] = {{outpipe[0], POLLIN, 0}, {errpipe[0], POLLIN, 0}};
    std::string *sinks[2] = {&stdout_out, &stderr_out};
    const size_t caps[2] = {max_bytes, 4096};
    while (fds[0].fd >= 0 || fds[1].fd >= 0) {
        if (poll(fds, 2, -1) < 0) {
            if (errno == EINTR) continue;
            break;
        }
        for (int i = 0; i < 2; ++i) {
            if (fds[i].fd < 0 || !fds[i].revents) continue;
            ssize_t n = read(fds[i].fd, buf, sizeof(buf));
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) {
                close(fds[i].fd);
                fds[i].fd = -1;
                continue;
            }
            if (sinks[i]->size() < caps[i])
                sinks[i]->append(buf, std::min(static_cast<size_t>(n), caps[i] - sinks[i]->size()));
        }
    }
    for (auto &p : fds) if (p.fd >= 0) close(p.fd);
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
    int child_count = do_peek ? 0 : -1;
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

// ── Mounts: which folders are behind a network ───────────────────────────
// On those every lstat or opendir can cost a round trip, and one made against a
// server that is gone blocks. Answered from mountinfo, which never asks the server.

struct MountInfo { std::string mount, fstype; };

static std::string mountinfo_unescape(const std::string &in) {
    std::string out;
    out.reserve(in.size());
    for (size_t i = 0; i < in.size(); ++i) {
        if (in[i] == '\\' && i + 3 < in.size() && in[i + 1] >= '0' && in[i + 1] <= '3') {
            out.push_back(static_cast<char>(((in[i + 1] - '0') << 6) | ((in[i + 2] - '0') << 3) | (in[i + 3] - '0')));
            i += 3;
        } else {
            out.push_back(in[i]);
        }
    }
    return out;
}

static std::vector<MountInfo> read_mounts() {
    std::vector<MountInfo> out;
    const char *override_file = std::getenv("II_FM_MOUNTINFO");   // tests
    std::ifstream f(override_file ? override_file : "/proc/self/mountinfo");
    std::string line;
    while (std::getline(f, line)) {
        std::istringstream iss(line);
        std::string id, parent, dev, root, mnt, tok, fstype;
        if (!(iss >> id >> parent >> dev >> root >> mnt)) continue;
        while (iss >> tok && tok != "-") {}
        if (!(iss >> fstype)) continue;
        out.push_back({mountinfo_unescape(mnt), fstype});
    }
    return out;
}

static bool is_network_fstype(const std::string &t) {
    static const std::unordered_set<std::string> remote = {
        "nfs", "nfs4", "cifs", "smb3", "smb", "smbfs", "9p", "ceph", "afs", "kafs", "coda", "ncpfs",
        "davfs", "lustre", "glusterfs", "beegfs", "orangefs", "pvfs2", "fuse"};
    static const std::unordered_set<std::string> local_fuse = {
        "fuse.mergerfs", "fuse.unionfs", "fuse.unionfs-fuse", "fuse.fuse-overlayfs", "fuse.bindfs", "fuse.portal",
        "fuse.gocryptfs", "fuse.cryfs", "fuse.encfs", "fuse.veracrypt", "fuse.securefs", "fuse.lxcfs",
        "fuse.ntfs", "fuse.ntfs-3g", "fuse.exfat", "fuse.apfs", "fuse.hfsplus", "fuse.ext2", "fuse.squashfuse",
        "fuse.squashfuse_ll", "fuse.archivemount", "fuse.fuseiso", "fuse.dwarfs", "fuse.ratarmount", "fuse.zfs-fuse"};
    if (remote.count(t)) return true;
    return t.rfind("fuse.", 0) == 0 && !local_fuse.count(t);
}

static bool path_under(const std::string &p, const std::string &base) {
    if (base == "/") return true;
    return p.compare(0, base.size(), base) == 0 && (p.size() == base.size() || p[base.size()] == '/');
}

static bool is_network_path(const std::string &real, const std::vector<MountInfo> &mounts) {
    const MountInfo *best = nullptr;
    for (const auto &m : mounts)
        if (path_under(real, m.mount) && (!best || m.mount.size() >= best->mount.size())) best = &m;
    return best && is_network_fstype(best->fstype);
}

// The folder a path really is (through symlinks), without reading it.
static std::string real_dir_path(const std::string &path) {
    int fd = open(path.c_str(), O_PATH | O_CLOEXEC);
    if (fd < 0) return path;
    char buf[4096];
    ssize_t n = readlink(("/proc/self/fd/" + std::to_string(fd)).c_str(), buf, sizeof(buf));
    close(fd);
    return n > 0 && buf[0] == '/' ? std::string(buf, static_cast<size_t>(n)) : path;
}

static bool is_network_dir(const std::string &path) {
    return is_network_path(real_dir_path(path), read_mounts());
}

// ── GIO, loaded at run time (the binary links to nothing extra) ──────────
// A GVFS mount (smb://, sftp://, dav://…) lists a folder with every attribute in one
// request, but its FUSE side only remembers them for about a second: past that, each
// lstat is a round trip of its own, one after the other. Asking GIO keeps them.
struct GioApi {
    void *(*file_new_for_path)(const char *) = nullptr;
    int (*file_is_native)(void *) = nullptr;
    void *(*enumerate)(void *, const char *, int, void *, void **) = nullptr;
    void *(*next_file)(void *, void *, void **) = nullptr;
    const char *(*info_name)(void *) = nullptr;
    int (*info_type)(void *) = nullptr;
    int (*info_bool)(void *, const char *) = nullptr;
    unsigned int (*info_u32)(void *, const char *) = nullptr;
    unsigned long long (*info_u64)(void *, const char *) = nullptr;
    void (*unref)(void *) = nullptr;
    bool ok = false;

    GioApi() {
        void *gio = dlopen("libgio-2.0.so.0", RTLD_LAZY | RTLD_LOCAL);
        void *gobj = dlopen("libgobject-2.0.so.0", RTLD_LAZY | RTLD_LOCAL);
        if (!gio || !gobj) return;
        ok = load(gio, "g_file_new_for_path", file_new_for_path) && load(gio, "g_file_is_native", file_is_native) &&
             load(gio, "g_file_enumerate_children", enumerate) && load(gio, "g_file_enumerator_next_file", next_file) &&
             load(gio, "g_file_info_get_name", info_name) && load(gio, "g_file_info_get_file_type", info_type) &&
             load(gio, "g_file_info_get_attribute_boolean", info_bool) &&
             load(gio, "g_file_info_get_attribute_uint32", info_u32) &&
             load(gio, "g_file_info_get_attribute_uint64", info_u64) && load(gobj, "g_object_unref", unref);
    }
    template <typename F> static bool load(void *lib, const char *name, F &fn) {
        fn = reinterpret_cast<F>(dlsym(lib, name));
        return fn != nullptr;
    }
};

// ── Folder listing ───────────────────────────────────────────────────────

struct ListEntry {
    std::string name;
    bool is_dir = false, is_sym = false;
    bool type_known = false;   // readdir said what it is; size and date still to come
    bool done = false;         // everything below is filled
    bool gone = false;
    bool peek = false;         // a local subfolder whose contents get counted
    bool peeked = false;
    bool remote_mount = false; // a network mount point (or a sleeping automount)
    long long size = 0, mtime = 0;
    int child_count = -1;
    std::vector<std::string> previews;
};

class Lister {
public:
    Lister(std::string path, bool hidden, bool stream) : path_(std::move(path)), hidden_(hidden), stream_(stream) {}

    int run(const std::string &known_rev, bool want_snapshot);

private:
    using Clock = std::chrono::steady_clock;

    std::string full(const std::string &name) const { return (path_ == "/" ? "" : path_) + "/" + name; }

    void append(std::string &out, const ListEntry &e) const {
        std::string ext = e.is_dir ? "" : ext_of(e.name);
        for (char &c : ext) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
        out += "{\"path\":"; out += jstr(full(e.name));
        out += ",\"name\":"; out += jstr(e.name);
        out += ",\"isDir\":"; out += e.is_dir ? "true" : "false";
        out += ",\"isSymlink\":"; out += e.is_sym ? "true" : "false";
        out += ",\"hidden\":"; out += e.name[0] == '.' ? "true" : "false";
        out += ",\"size\":"; out += std::to_string(e.is_dir ? 0LL : e.size);
        out += ",\"mtime\":"; out += std::to_string(e.mtime);
        out += ",\"kind\":"; out += jstr(kind_from_name(e.name, e.is_dir));
        out += ",\"ext\":"; out += jstr(ext);
        if (!e.done) out += ",\"pending\":true";
        if (e.is_dir) {
            out += ",\"childCount\":"; out += std::to_string(e.child_count);
            out += ",\"previews\":[";
            for (size_t i = 0; i < e.previews.size(); ++i) {
                if (i) out.push_back(',');
                out += jstr(e.previews[i]);
            }
            out.push_back(']');
        }
        out.push_back('}');
    }

    std::string dir_json() const {
        std::string base = path_ == "/" ? "/" : fs::path(path_).filename().string();
        return "\"dir\":{\"path\":" + jstr(path_) + ",\"name\":" + jstr(base) + ",\"mtime\":" + std::to_string(dir_mtime_) +
               ",\"network\":" + (network_ ? "true" : "false") + ",\"totalBytes\":" + std::to_string(total_b_) +
               ",\"freeBytes\":" + std::to_string(free_b_) + "}";
    }

    // Prints what is known so far. Called with `mtx_` held (or before any worker runs).
    void emit_partial() {
        std::string out = "{\"ok\":true,\"backend\":\"cpp\",\"partial\":true," + dir_json() + ",\"items\":[";
        bool first = true;
        for (const auto &e : entries_) {
            if (e.gone || !(e.done || e.type_known)) continue;
            if (!first) out.push_back(',');
            first = false;
            append(out, e);
        }
        out += "]}\n";
        if (first) return;
        fwrite(out.data(), 1, out.size(), stdout);
        fflush(stdout);
    }

    // Partial lines at 120 ms, then each time twice as far apart: every one is a new
    // model for the view, and a big folder must not spend its time redrawing.
    bool partial_due() {
        const auto now = Clock::now();
        if (!stream_ || now < next_emit_) return false;
        if (entries_.size() < 24 && now - start_ < std::chrono::seconds(1)) {   // not worth a redraw yet
            next_emit_ = now + std::chrono::milliseconds(60);
            return false;
        }
        step_ = std::min(step_ * 2, std::chrono::milliseconds(8000));
        next_emit_ = now + step_;
        return true;
    }

    void stat_entry(ListEntry &e) {
        const std::string p = full(e.name);
        struct stat lst {}, st {};
        // A mount point's cached attributes will do: its server may be gone.
        const int flags = AT_SYMLINK_NOFOLLOW | AT_NO_AUTOMOUNT | (e.remote_mount ? AT_STATX_DONT_SYNC : 0);
        struct statx sx {};
        bool have = false;
        if (statx(AT_FDCWD, p.c_str(), flags, STATX_BASIC_STATS, &sx) == 0) {
            lst.st_mode = sx.stx_mode;
            lst.st_size = static_cast<off_t>(sx.stx_size);
            lst.st_mtim.tv_sec = sx.stx_mtime.tv_sec;
            lst.st_mtim.tv_nsec = sx.stx_mtime.tv_nsec;
            have = true;
        } else if (errno == ENOSYS || errno == EINVAL) {
            have = lstat(p.c_str(), &lst) == 0;
        }
        ListEntry r = e;
        if (!have) {
            r.gone = true;
        } else {
            r.is_sym = S_ISLNK(lst.st_mode);
            const bool ok = !r.is_sym || stat(p.c_str(), &st) == 0;
            const struct stat &t = r.is_sym && ok ? st : lst;
            r.is_dir = ok && S_ISDIR(t.st_mode);
            r.size = static_cast<long long>(t.st_size);
            r.mtime = stat_mtime_ms(lst);
            r.peek = r.is_dir && !network_ && !r.remote_mount && !(r.is_sym && is_network_path(real_dir_path(p), mounts_));
        }
        r.done = true;
        std::lock_guard<std::mutex> lk(mtx_);
        e = std::move(r);
    }

    void peek_entry(ListEntry &e) {
        int count = 0;
        std::vector<std::string> previews;
        peek_folder(full(e.name), hidden_, count, previews);
        std::lock_guard<std::mutex> lk(mtx_);
        e.child_count = count;
        e.previews = std::move(previews);
        e.peeked = true;
    }

    // Runs `fn` over `todo` in `workers` threads, printing partial lines meanwhile.
    template <typename F> void parallel(const std::vector<size_t> &todo, unsigned workers, F fn) {
        if (todo.empty()) return;
        std::atomic<size_t> next{0};
        size_t finished = 0;
        std::condition_variable cv;
        auto work = [&]() {
            for (size_t i; (i = next.fetch_add(1)) < todo.size();) fn(entries_[todo[i]]);
            std::lock_guard<std::mutex> lk(mtx_);
            ++finished;
            cv.notify_one();
        };
        workers = static_cast<unsigned>(std::min<size_t>(workers, todo.size()));
        std::vector<std::thread> pool;
        for (unsigned i = 0; i < workers; ++i) {
            try { pool.emplace_back(work); } catch (const std::system_error &) { break; }
        }
        if (pool.empty()) { work(); return; }
        {
            std::unique_lock<std::mutex> lk(mtx_);
            while (finished < pool.size()) {
                if (!stream_) { cv.wait(lk); continue; }
                cv.wait_until(lk, next_emit_);
                if (finished < pool.size() && partial_due()) emit_partial();
            }
        }
        for (auto &t : pool) t.join();
    }

    bool read_gio();
    bool read_posix(std::string &error);
    void mark_mount_points(const std::string &real);
    std::string snapshot_path() const;
    void print_snapshot(const std::string &file) const;
    void save_snapshot(const std::string &file, const std::string &body) const;

    std::string path_;
    bool hidden_, stream_;
    bool network_ = false;
    std::vector<MountInfo> mounts_;
    std::vector<ListEntry> entries_;
    std::mutex mtx_;
    long long dir_mtime_ = 0;
    unsigned long long total_b_ = 0, free_b_ = 0;
    std::chrono::milliseconds step_{240};
    const Clock::time_point start_ = Clock::now();
    Clock::time_point next_emit_ = start_ + std::chrono::milliseconds(120);
};

// Every attribute from one enumeration. False when GIO cannot serve this folder.
bool Lister::read_gio() {
    static GioApi g;
    if (!g.ok) return false;
    void *file = g.file_new_for_path(path_.c_str());
    if (!file) return false;
    if (g.file_is_native(file)) { g.unref(file); return false; }
    void *err = nullptr;
    void *en = g.enumerate(file,
        "standard::name,standard::type,standard::size,standard::is-symlink,time::modified,time::modified-usec",
        1 /* NOFOLLOW_SYMLINKS */, nullptr, &err);
    g.unref(file);
    if (!en) return false;
    while (void *info = g.next_file(en, nullptr, &err)) {
        ListEntry e;
        if (const char *nm = g.info_name(info)) e.name = nm;
        const int type = g.info_type(info);   // 2 directory, 3 symbolic link
        e.is_sym = type == 3 || g.info_bool(info, "standard::is-symlink");
        e.is_dir = type == 2;
        e.size = static_cast<long long>(g.info_u64(info, "standard::size"));
        e.mtime = static_cast<long long>(g.info_u64(info, "time::modified")) * 1000LL +
                  g.info_u32(info, "time::modified-usec") / 1000;
        e.done = !e.is_sym;   // a link's target still has to be looked at
        g.unref(info);
        if (e.name.empty() || (!hidden_ && e.name[0] == '.')) continue;
        entries_.push_back(std::move(e));
        if (partial_due()) emit_partial();
    }
    g.unref(en);
    if (err) entries_.clear();   // cut short: let the plain path answer, or say why not
    return err == nullptr;
}

bool Lister::read_posix(std::string &error) {
    DIR *d = opendir(path_.c_str());
    if (!d) {
        error = errno == ENOENT || errno == ENOTDIR ? "Directory not readable: " + path_
                                                    : std::string("opendir failed: ") + std::strerror(errno);
        return false;
    }
    struct stat dst {};
    if (fstat(dirfd(d), &dst) == 0) dir_mtime_ = stat_mtime_ms(dst);
    struct dirent *ent;
    while ((ent = readdir(d)) != nullptr) {
        const char *nm = ent->d_name;
        if (nm[0] == '.' && (nm[1] == '\0' || (nm[1] == '.' && nm[2] == '\0'))) continue;
        if (!hidden_ && nm[0] == '.') continue;
        ListEntry e;
        e.name = nm;
        e.type_known = ent->d_type != DT_UNKNOWN && ent->d_type != DT_LNK;
        e.is_dir = ent->d_type == DT_DIR;
        entries_.push_back(std::move(e));
        if (partial_due()) emit_partial();
    }
    closedir(d);
    return true;
}

// Opening an automount point mounts it, and a dead server's mount never answers.
void Lister::mark_mount_points(const std::string &real) {
    std::map<std::string, bool> under;
    const std::string prefix = real == "/" ? "/" : real + "/";
    for (const auto &m : mounts_) {
        if (m.mount.size() <= prefix.size() || m.mount.compare(0, prefix.size(), prefix) != 0) continue;
        const std::string name = m.mount.substr(prefix.size());
        if (name.find('/') == std::string::npos)
            under[name] = m.fstype == "autofs" || is_network_fstype(m.fstype);   // the last mount is the visible one
    }
    if (under.empty()) return;
    for (auto &e : entries_) {
        auto it = under.find(e.name);
        if (it != under.end()) e.remote_mount = it->second;
    }
}

// The last listing of each network folder, for the next window to show while it asks
// the server again. In the runtime directory: private, in memory, gone at logout.
std::string Lister::snapshot_path() const {
    const char *run = std::getenv("XDG_RUNTIME_DIR");
    if (!run || run[0] != '/') return "";
    unsigned long long h = 1469598103934665603ULL;
    for (unsigned char c : path_ + (hidden_ ? "\n1" : "\n0")) h = (h ^ c) * 1099511628211ULL;
    char name[32];
    std::snprintf(name, sizeof(name), "%016llx.json", h);
    return std::string(run) + "/ii-filemanager/dirs/" + name;
}

void Lister::print_snapshot(const std::string &file) const {
    std::ifstream f(file, std::ios::binary);
    if (!f) return;
    std::string head, body;
    if (!std::getline(f, head) || head != path_ || !std::getline(f, body) || body.empty() || body.back() != '}') return;
    const std::string out = "{\"partial\":true,\"snapshot\":true," + body.substr(1) + "\n";
    fwrite(out.data(), 1, out.size(), stdout);
    fflush(stdout);
}

void Lister::save_snapshot(const std::string &file, const std::string &body) const {
    constexpr size_t max_files = 48, max_bytes = 2 * 1024 * 1024;
    std::error_code ec;
    if (body.size() > max_bytes || path_.find('\n') != std::string::npos) { fs::remove(file, ec); return; }
    const fs::path dir = fs::path(file).parent_path();
    fs::create_directories(dir, ec);
    if (ec) return;
    const std::string tmp = file + "." + std::to_string(getpid());
    int fd = open(tmp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return;
    const std::string data = path_ + "\n" + body;
    size_t off = 0;
    while (off < data.size()) {
        ssize_t n = write(fd, data.data() + off, data.size() - off);
        if (n <= 0) break;
        off += static_cast<size_t>(n);
    }
    close(fd);
    if (off != data.size() || rename(tmp.c_str(), file.c_str()) != 0) { unlink(tmp.c_str()); return; }

    std::vector<std::pair<fs::file_time_type, fs::path>> files;
    for (const auto &de : fs::directory_iterator(dir, ec)) {
        auto t = de.last_write_time(ec);
        if (!ec) files.emplace_back(t, de.path());
    }
    if (files.size() <= max_files) return;
    std::sort(files.begin(), files.end());
    for (size_t i = 0; i + max_files < files.size(); ++i) fs::remove(files[i].second, ec);
}

int Lister::run(const std::string &known_rev, bool want_snapshot) {
    const std::string real = real_dir_path(path_);
    mounts_ = read_mounts();
    network_ = is_network_path(real, mounts_);
    const std::string snapshot = network_ && stream_ ? snapshot_path() : "";
    if (want_snapshot && !snapshot.empty()) print_snapshot(snapshot);

    // Free space is one more round trip, and the one a slow server answers last: ask
    // alongside, and do not hold the listing for it.
    struct Space { std::mutex m; std::condition_variable cv; bool done = false; unsigned long long total = 0, free = 0; };
    auto space = std::make_shared<Space>();
    auto ask_space = [space, p = path_]() {
        struct statvfs vfs {};
        const bool ok = statvfs(p.c_str(), &vfs) == 0;
        std::lock_guard<std::mutex> lk(space->m);
        if (ok) {
            space->total = static_cast<unsigned long long>(vfs.f_blocks) * vfs.f_frsize;
            space->free = static_cast<unsigned long long>(vfs.f_bavail) * vfs.f_frsize;
        }
        space->done = true;
        space->cv.notify_one();
    };
    if (network_) {
        try { std::thread(ask_space).detach(); } catch (const std::system_error &) { space->done = true; }
    } else {
        ask_space();
    }

    std::string error;
    if (!(network_ && real.find("/gvfs/") != std::string::npos && read_gio()) && !read_posix(error)) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(error) << "}\n";
        return 1;
    }
    mark_mount_points(real);

    std::vector<size_t> todo;
    for (size_t i = 0; i < entries_.size(); ++i)
        if (!entries_[i].done) todo.push_back(i);
    if (network_) {
        parallel(todo, 24, [this](ListEntry &e) { stat_entry(e); });
    } else {
        for (size_t i : todo) stat_entry(entries_[i]);
        todo.clear();
        for (size_t i = 0; i < entries_.size(); ++i)
            if (entries_[i].peek) todo.push_back(i);
        if (todo.size() < 24) {
            for (size_t i : todo) {
                peek_entry(entries_[i]);
                if (partial_due()) emit_partial();
            }
        } else {
            parallel(todo, 8, [this](ListEntry &e) { peek_entry(e); });
        }
    }

    {
        std::unique_lock<std::mutex> lk(space->m);
        space->cv.wait_for(lk, std::chrono::milliseconds(150), [&] { return space->done; });
        total_b_ = space->total;
        free_b_ = space->free;
    }

    // Order-independent: a server may answer the same folder in another order.
    unsigned long long sum = 0;
    std::string items;
    items.reserve(entries_.size() * 256);
    for (const auto &e : entries_) {
        if (e.gone) continue;
        const size_t at = items.size() + (items.empty() ? 0 : 1);
        if (!items.empty()) items.push_back(',');
        append(items, e);
        unsigned long long h = 1469598103934665603ULL;
        for (size_t i = at; i < items.size(); ++i) h = (h ^ static_cast<unsigned char>(items[i])) * 1099511628211ULL;
        sum += h;
    }
    char rev[40];
    std::snprintf(rev, sizeof(rev), "c%zu-%016llx", entries_.size(), sum);

    std::string out = "{\"ok\":true,\"backend\":\"cpp\",\"rev\":\"" + std::string(rev) + "\"," + dir_json();
    if (!snapshot.empty()) save_snapshot(snapshot, out + ",\"items\":[" + items + "]}");
    out += known_rev == rev ? ",\"unchanged\":true,\"items\":[]}\n" : ",\"items\":[" + items + "]}\n";
    fwrite(out.data(), 1, out.size(), stdout);
    fflush(stdout);
    // A statvfs still waiting on a dead server must not keep the process.
    _exit(0);
}

static int cmd_list(const std::string &raw_path, bool show_hidden, bool stream, bool snapshot, const std::string &rev) {
    return Lister(expand_path(raw_path), show_hidden, stream).run(rev, snapshot);
}

static inline bool icontains_cstr(const char *hay, const char *needle_lower, size_t nlen) {
    if (nlen == 0) return true;
    const unsigned char first = static_cast<unsigned char>(needle_lower[0]);
    for (const char *p = hay; *p != '\0'; ++p) {
        unsigned char c = static_cast<unsigned char>(*p);
        if (c >= 'A' && c <= 'Z') c = static_cast<unsigned char>(c + 32);
        if (c != first) continue;
        size_t i = 1;
        for (; i < nlen; ++i) {
            unsigned char hc = static_cast<unsigned char>(p[i]);
            if (hc == '\0') return false;
            if (hc >= 'A' && hc <= 'Z') hc = static_cast<unsigned char>(hc + 32);
            if (hc != static_cast<unsigned char>(needle_lower[i])) break;
        }
        if (i == nlen) return true;
    }
    return false;
}

static inline bool should_skip_search_dir(const char *nm, bool is_root_slash) {
    if (is_root_slash) {
        if (std::strcmp(nm, "proc") == 0 || std::strcmp(nm, "sys") == 0 ||
            std::strcmp(nm, "dev") == 0 || std::strcmp(nm, "run") == 0)
            return true;
    }
    return std::strcmp(nm, ".git") == 0 ||
           std::strcmp(nm, "node_modules") == 0 ||
           std::strcmp(nm, "__pycache__") == 0 ||
           std::strcmp(nm, ".cache") == 0 ||
           std::strcmp(nm, ".cargo") == 0 ||
           std::strcmp(nm, ".rustup") == 0 ||
           std::strcmp(nm, ".npm") == 0 ||
           std::strcmp(nm, ".venv") == 0 ||
           std::strcmp(nm, "venv") == 0 ||
           std::strcmp(nm, "target") == 0;
}

static int cmd_search(const std::string &raw_root, const std::string &query, bool show_hidden, int limit) {
    std::string root = expand_path(raw_root);
    std::string q = to_lower(query);
    if (q.empty() || limit <= 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[]}\n";
        return 0;
    }
    const char *qptr = q.c_str();
    const size_t qlen = q.size();
    auto t0 = std::chrono::steady_clock::now();

    std::deque<std::string> queue;
    queue.push_back(root);
    std::mutex q_mtx;
    std::condition_variable q_cv;
    int active_workers = 0;

    std::mutex res_mtx;
    std::vector<std::string> items;
    items.reserve(static_cast<size_t>(std::min(limit, 256)));
    std::atomic<int> found_count{0};
    std::atomic<int> dirs_visited{0};
    std::atomic<bool> stop{false};

    unsigned int hw = std::thread::hardware_concurrency();
    int num_threads = static_cast<int>(std::min(8u, std::max(2u, hw > 0 ? hw : 4u)));

    auto worker = [&]() {
        std::vector<std::string> local_dirs;
        local_dirs.reserve(32);
        while (!stop.load(std::memory_order_relaxed)) {
            std::string cur;
            {
                std::unique_lock<std::mutex> lk(q_mtx);
                q_cv.wait(lk, [&]() {
                    return stop.load(std::memory_order_relaxed) || !queue.empty() || active_workers == 0;
                });
                if (stop.load(std::memory_order_relaxed)) break;
                if (queue.empty()) {
                    if (active_workers == 0) break;
                    continue;
                }
                cur = std::move(queue.front());
                queue.pop_front();
                ++active_workers;
            }

            if ((dirs_visited.fetch_add(1, std::memory_order_relaxed) & 255) == 0) {
                auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                    std::chrono::steady_clock::now() - t0).count();
                if (ms > 3500) {
                    stop.store(true, std::memory_order_relaxed);
                    q_cv.notify_all();
                }
            }

            if (!stop.load(std::memory_order_relaxed)) {
                DIR *d = opendir(cur.c_str());
                if (d) {
                    const bool is_root_slash = (cur == "/");
                    const std::string prefix = is_root_slash ? "/" : (cur + "/");
                    local_dirs.clear();
                    struct dirent *ent;
                    while (!stop.load(std::memory_order_relaxed) && (ent = readdir(d)) != nullptr) {
                        const char *nm = ent->d_name;
                        if (nm[0] == '.' && (nm[1] == '\0' || (nm[1] == '.' && nm[2] == '\0'))) continue;
                        if (!show_hidden && nm[0] == '.') continue;

                        const bool matched = icontains_cstr(nm, qptr, qlen);
                        unsigned char dt = ent->d_type;
                        bool is_dir = (dt == DT_DIR);
                        bool is_sym = (dt == DT_LNK);
                        bool need_stat = matched || (dt == DT_UNKNOWN);

                        if (!need_stat) {
                            if (is_dir && !should_skip_search_dir(nm, is_root_slash))
                                local_dirs.push_back(prefix + nm);
                            continue;
                        }

                        std::string full = prefix + nm;
                        struct stat lst {};
                        if (lstat(full.c_str(), &lst) != 0) continue;
                        is_sym = S_ISLNK(lst.st_mode);
                        is_dir = S_ISDIR(lst.st_mode);

                        if (matched) {
                            int slot = found_count.fetch_add(1, std::memory_order_relaxed);
                            if (slot < limit) {
                                std::string serialized = serialize_item(full, std::string(nm), lst, lst, is_dir, is_sym, show_hidden, false);
                                std::lock_guard<std::mutex> rlk(res_mtx);
                                items.push_back(std::move(serialized));
                            }
                            if (slot + 1 >= limit) {
                                stop.store(true, std::memory_order_relaxed);
                                q_cv.notify_all();
                                break;
                            }
                        }
                        if (is_dir && !is_sym && !should_skip_search_dir(nm, is_root_slash))
                            local_dirs.push_back(std::move(full));
                    }
                    closedir(d);
                }
            }

            {
                std::lock_guard<std::mutex> lk(q_mtx);
                if (!stop.load(std::memory_order_relaxed) && !local_dirs.empty()) {
                    for (auto &sub : local_dirs)
                        queue.push_back(std::move(sub));
                }
                --active_workers;
                if (queue.empty() && active_workers == 0)
                    stop.store(true, std::memory_order_relaxed);
            }
            q_cv.notify_all();
        }
    };

    std::vector<std::thread> threads;
    threads.reserve(static_cast<size_t>(num_threads));
    for (int i = 0; i < num_threads; ++i)
        threads.emplace_back(worker);
    for (auto &th : threads)
        th.join();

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

struct TrashRoot {
    std::string base_dir;
    std::string mount_root;
    bool is_home = false;
};

static std::string unescape_proc_mount_path(const std::string &in) {
    std::string out;
    out.reserve(in.size());
    for (size_t i = 0; i < in.size(); ++i) {
        if (in[i] == '\\' && i + 3 < in.size() &&
            in[i + 1] >= '0' && in[i + 1] <= '7' &&
            in[i + 2] >= '0' && in[i + 2] <= '7' &&
            in[i + 3] >= '0' && in[i + 3] <= '7') {
            int val = (in[i + 1] - '0') * 64 + (in[i + 2] - '0') * 8 + (in[i + 3] - '0');
            out.push_back(static_cast<char>(val));
            i += 3;
        } else {
            out.push_back(in[i]);
        }
    }
    return out;
}

static bool is_pseudo_fstype(const std::string &fs_type) {
    static const std::unordered_set<std::string> skip = {
        "proc", "sysfs", "tmpfs", "devtmpfs", "devpts", "cgroup", "cgroup2",
        "pstore", "bpf", "tracefs", "debugfs", "securityfs", "configfs",
        "fusectl", "hugetlbfs", "mqueue", "ramfs", "autofs", "efivarfs",
        "nsfs", "overlay", "squashfs", "fuse.portal", "fuse.gvfsd-fuse",
        "fuse.doc", "rpc_pipefs"
    };
    return skip.count(fs_type) > 0;
}

static std::vector<TrashRoot> discover_trash_dirs() {
    std::vector<TrashRoot> out;
    std::unordered_set<std::string> seen;

    std::string home_tr = trash_base_dir();
    out.push_back({home_tr, "", true});
    std::error_code ec;
    auto canon_home = fs::weakly_canonical(home_tr, ec);
    seen.insert(ec ? home_tr : canon_home.string());

    std::string uid_str = std::to_string(getuid());
    std::ifstream mounts("/proc/self/mounts");
    std::string line;
    while (std::getline(mounts, line)) {
        std::istringstream iss(line);
        std::string dev, mp_raw, fs_type;
        if (!(iss >> dev >> mp_raw >> fs_type)) continue;
        if (is_pseudo_fstype(fs_type)) continue;
        std::string mp = unescape_proc_mount_path(mp_raw);
        if (mp.empty()) continue;
        while (mp.size() > 1 && mp.back() == '/') mp.pop_back();
        std::string pref = (mp == "/") ? "" : mp;

        std::string cands[2] = {
            pref + "/.Trash-" + uid_str,
            pref + "/.Trash/" + uid_str
        };
        for (const auto &cand : cands) {
            struct stat st {};
            if (lstat(cand.c_str(), &st) != 0 || !S_ISDIR(st.st_mode))
                continue;
            struct stat st_info {}, st_files {};
            bool has_info = (stat((cand + "/info").c_str(), &st_info) == 0 && S_ISDIR(st_info.st_mode));
            bool has_files = (stat((cand + "/files").c_str(), &st_files) == 0 && S_ISDIR(st_files.st_mode));
            if (!has_info && !has_files)
                continue;
            std::error_code cec;
            auto canon = fs::weakly_canonical(cand, cec);
            std::string key = cec ? cand : canon.string();
            if (!seen.insert(key).second)
                continue;
            out.push_back({cand, mp, false});
        }
    }
    return out;
}

static bool resolve_trash_token(const std::string &token, const std::vector<TrashRoot> &roots,
                                TrashRoot &out_root, std::string &out_name) {
    if (roots.empty()) return false;
    auto sep = token.find("::");
    if (sep != std::string::npos) {
        std::string base = token.substr(0, sep);
        std::string name = token.substr(sep + 2);
        if (name.empty() || name.find('/') != std::string::npos || name == "." || name == "..")
            return false;
        for (const auto &r : roots) {
            if (r.base_dir == base) {
                out_root = r;
                out_name = name;
                return true;
            }
        }
        return false;
    }
    if (token.empty() || token.find('/') != std::string::npos || token == "." || token == "..")
        return false;
    out_root = roots[0];
    out_name = token;
    return true;
}

static std::string resolve_trash_orig_path(const std::string &raw_orig, const TrashRoot &tr) {
    std::string orig = raw_orig;
    while (!orig.empty() && (orig.back() == '\r' || orig.back() == '\n'))
        orig.pop_back();
    if (!orig.empty() && orig[0] != '/') {
        std::string rel_base = tr.is_home ? home_dir() : tr.mount_root;
        if (rel_base == "/") orig = "/" + orig;
        else orig = rel_base + "/" + orig;
    }
    while (orig.size() > 1 && orig.back() == '/')
        orig.pop_back();
    return orig;
}

static int cmd_trash_list() {
    auto roots = discover_trash_dirs();
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    bool first = true;

    auto emit_item = [&](const TrashRoot &tr, const std::string &trash_name,
                         const std::string &file_path, const struct stat &lst,
                         const std::string &orig_path, const std::string &del_date) {
        bool is_dir = S_ISDIR(lst.st_mode);
        std::string disp_name = orig_path.empty() ? trash_name : fs::path(orig_path).filename().string();
        if (disp_name.empty()) disp_name = trash_name;
        std::string orig_dir = orig_path.empty() ? "" : fs::path(orig_path).parent_path().string();
        std::string kind = kind_from_name(disp_name, is_dir);
        std::string ext = is_dir ? "" : ext_of(disp_name);
        for (char &c : ext) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
        std::string trash_id = tr.is_home ? trash_name : (tr.base_dir + "::" + trash_name);

        if (!first) std::cout << ",";
        first = false;
        std::cout << "{"
                  << "\"trashName\":" << jstr(trash_id)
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
    };

    for (const auto &tr : roots) {
        std::string info_dir = tr.base_dir + "/info";
        std::string files_dir = tr.base_dir + "/files";
        std::unordered_set<std::string> seen_files;

        DIR *d = opendir(info_dir.c_str());
        if (d) {
            struct dirent *ent;
            while ((ent = readdir(d)) != nullptr) {
                std::string nm(ent->d_name);
                const std::string suffix = ".trashinfo";
                if (nm.size() <= suffix.size() || nm.compare(nm.size() - suffix.size(), suffix.size(), suffix) != 0)
                    continue;
                std::string trash_name = nm.substr(0, nm.size() - suffix.size());
                std::string orig_raw, del_date;
                std::ifstream in(info_dir + "/" + nm);
                std::string line;
                while (std::getline(in, line)) {
                    if (!line.empty() && line.back() == '\r') line.pop_back();
                    if (line.rfind("Path=", 0) == 0) orig_raw = url_decode(line.substr(5));
                    else if (line.rfind("DeletionDate=", 0) == 0) del_date = line.substr(13);
                }
                std::string file_path = files_dir + "/" + trash_name;
                struct stat lst {};
                if (lstat(file_path.c_str(), &lst) != 0) continue;
                seen_files.insert(trash_name);
                std::string orig_path = resolve_trash_orig_path(orig_raw, tr);
                emit_item(tr, trash_name, file_path, lst, orig_path, del_date);
            }
            closedir(d);
        }

        // Also surface any orphan entries present in files/ without a matching .trashinfo.
        DIR *fd = opendir(files_dir.c_str());
        if (fd) {
            struct dirent *ent;
            while ((ent = readdir(fd)) != nullptr) {
                std::string nm(ent->d_name);
                if (nm == "." || nm == ".." || seen_files.count(nm) > 0)
                    continue;
                std::string file_path = files_dir + "/" + nm;
                struct stat lst {};
                if (lstat(file_path.c_str(), &lst) != 0) continue;
                emit_item(tr, nm, file_path, lst, "", "");
            }
            closedir(fd);
        }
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
    auto roots = discover_trash_dirs();
    int restored = 0;
    for (const auto &token : names) {
        TrashRoot tr;
        std::string tn;
        if (!resolve_trash_token(token, roots, tr, tn)) continue;
        std::string info_p = tr.base_dir + "/info/" + tn + ".trashinfo";
        std::string file_p = tr.base_dir + "/files/" + tn;
        std::ifstream in(info_p);
        std::string line, orig_raw;
        while (std::getline(in, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line.rfind("Path=", 0) == 0) orig_raw = url_decode(line.substr(5));
        }
        std::string orig = resolve_trash_orig_path(orig_raw, tr);
        if (orig.empty()) {
            std::string rel_base = tr.is_home ? home_dir() : tr.mount_root;
            orig = (rel_base == "/" ? "/" : (rel_base + "/")) + tn;
        }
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
    auto roots = discover_trash_dirs();
    int deleted = 0;
    for (const auto &token : names) {
        TrashRoot tr;
        std::string tn;
        if (!resolve_trash_token(token, roots, tr, tn)) continue;
        std::error_code ec;
        fs::remove_all(tr.base_dir + "/files/" + tn, ec);
        fs::remove(tr.base_dir + "/info/" + tn + ".trashinfo", ec);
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
    auto roots = discover_trash_dirs();
    std::error_code ec;
    for (const auto &tr : roots) {
        for (auto &sub : {"/files", "/info"}) {
            if (fs::exists(tr.base_dir + sub, ec)) {
                for (const auto &entry : fs::directory_iterator(tr.base_dir + sub, ec)) {
                    fs::remove_all(entry.path(), ec);
                }
            }
        }
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
    return 0;
}

static bool is_recent_skip_dir(const std::string &name) {
    static const std::unordered_set<std::string> skip = {
        "node_modules", "__pycache__", "venv", ".venv", "target", "build", "dist",
        "vendor", "cache", "Cache", "Caches", "Trash", ".git", ".hg", ".svn"
    };
    return skip.count(name) > 0;
}

static bool is_recent_temp_file(const std::string &name) {
    if (name.empty() || name[0] == '.' || name.back() == '~') return true;
    auto ends_with = [&](const char *suf) {
        size_t sl = std::strlen(suf);
        return name.size() >= sl && name.compare(name.size() - sl, sl, suf) == 0;
    };
    return ends_with(".part") || ends_with(".crdownload") || ends_with(".tmp") ||
           ends_with(".download") || ends_with(".swp") || ends_with(".swo");
}

static std::vector<std::string> discover_recent_user_dirs() {
    std::string home = home_dir();
    std::vector<std::string> dirs;
    std::unordered_set<std::string> seen;
    auto add_dir = [&](std::string p) {
        while (p.size() > 1 && p.back() == '/') p.pop_back();
        if (p.empty() || p == home || p == "/") return;
        struct stat st {};
        if (stat(p.c_str(), &st) == 0 && S_ISDIR(st.st_mode)) {
            if (seen.insert(p).second) dirs.push_back(std::move(p));
        }
    };

    const char *xdg_cfg = std::getenv("XDG_CONFIG_HOME");
    std::string ud_path = ((xdg_cfg && *xdg_cfg) ? std::string(xdg_cfg) : (home + "/.config")) + "/user-dirs.dirs";
    std::ifstream udf(ud_path);
    if (udf) {
        static const std::unordered_set<std::string> want_keys = {
            "XDG_DOWNLOAD_DIR", "XDG_DOCUMENTS_DIR", "XDG_PICTURES_DIR",
            "XDG_VIDEOS_DIR", "XDG_MUSIC_DIR", "XDG_DESKTOP_DIR"
        };
        std::string line;
        while (std::getline(udf, line)) {
            size_t i = 0;
            while (i < line.size() && (line[i] == ' ' || line[i] == '\t')) ++i;
            if (i >= line.size() || line[i] == '#') continue;
            auto eq = line.find('=', i);
            if (eq == std::string::npos) continue;
            std::string key = line.substr(i, eq - i);
            if (!want_keys.count(key)) continue;
            std::string val = line.substr(eq + 1);
            while (!val.empty() && (val.back() == '\r' || val.back() == ' ' || val.back() == '\t')) val.pop_back();
            if (val.size() >= 2 && val.front() == '"' && val.back() == '"')
                val = val.substr(1, val.size() - 2);
            if (val.rfind("$HOME/", 0) == 0) val = home + val.substr(5);
            else if (val == "$HOME") val = home;
            add_dir(val);
        }
    }
    for (const char *sub : {"Downloads", "Documents", "Pictures", "Videos", "Music", "Desktop"}) {
        add_dir(home + "/" + sub);
    }
    return dirs;
}

static int cmd_recent(int limit) {
    struct RecItem {
        std::string path;
        std::string name;
        struct stat st;
        long long mtime_ms;
    };
    std::vector<RecItem> candidates;
    std::unordered_set<std::string> seen;

    auto add_candidate = [&](const std::string &path) {
        if (path.empty()) return;
        if (path.find("/.local/share/Trash/") != std::string::npos ||
            path.find("/.cache/") != std::string::npos) return;
        std::string name = fs::path(path).filename().string();
        if (is_recent_temp_file(name)) return;
        if (!seen.insert(path).second) return;
        struct stat st {};
        if (stat(path.c_str(), &st) != 0 || !S_ISREG(st.st_mode)) return;
        long long ms = static_cast<long long>(st.st_mtim.tv_sec) * 1000LL +
                       static_cast<long long>(st.st_mtim.tv_nsec) / 1000000LL;
        candidates.push_back({path, std::move(name), st, ms});
    };

    // 1. XDG recently-used.xbel (files opened/saved by GTK/Qt/portal apps anywhere on disk)
    const char *xdg = std::getenv("XDG_DATA_HOME");
    std::string xbel = ((xdg && *xdg) ? std::string(xdg) : (home_dir() + "/.local/share")) + "/recently-used.xbel";
    std::ifstream in(xbel);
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
            add_candidate(url_decode(tag.substr(href_p, href_e - href_p)));
        }
    }

    // 2. Bounded scan of XDG user directories (Downloads, Documents, Pictures, Videos, Music, Desktop)
    //    and top-level non-hidden files in $HOME so newly downloaded/created files always appear.
    int budget = 20000;
    auto scan_dir = [&](const std::string &root_dir, int max_depth) {
        std::vector<std::pair<std::string, int>> stack;
        stack.push_back({root_dir, 0});
        while (!stack.empty() && budget > 0) {
            auto [cur, depth] = stack.back();
            stack.pop_back();
            DIR *d = opendir(cur.c_str());
            if (!d) continue;
            struct dirent *ent;
            while ((ent = readdir(d)) != nullptr && budget > 0) {
                --budget;
                const char *nm = ent->d_name;
                if (nm[0] == '.') continue;
                std::string name(nm);
                std::string full = cur + "/" + name;
                struct stat st {};
                if (lstat(full.c_str(), &st) != 0) continue;
                if (S_ISLNK(st.st_mode)) continue;
                if (S_ISDIR(st.st_mode)) {
                    if (depth < max_depth && !is_recent_skip_dir(name)) {
                        // Skip git repositories cloned into Downloads/Documents so repo source files don't flood Recents.
                        struct stat git_st {};
                        std::string git_marker = full + "/.git";
                        if (lstat(git_marker.c_str(), &git_st) != 0) {
                            stack.push_back({std::move(full), depth + 1});
                        }
                    }
                } else if (S_ISREG(st.st_mode) && !is_recent_temp_file(name)) {
                    if (seen.insert(full).second) {
                        long long ms = static_cast<long long>(st.st_mtim.tv_sec) * 1000LL +
                                       static_cast<long long>(st.st_mtim.tv_nsec) / 1000000LL;
                        candidates.push_back({std::move(full), std::move(name), st, ms});
                    }
                }
            }
            closedir(d);
        }
    };

    for (const auto &ud : discover_recent_user_dirs()) {
        scan_dir(ud, 3);
    }
    scan_dir(home_dir(), 0);

    std::sort(candidates.begin(), candidates.end(), [](const RecItem &a, const RecItem &b) {
        return a.mtime_ms > b.mtime_ms;
    });

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    bool first = true;
    int count = 0;
    for (const auto &r : candidates) {
        if (count >= limit) break;
        if (!first) std::cout << ",";
        first = false;
        std::cout << serialize_item(r.path, r.name, r.st, r.st, false, false, true, false);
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

static std::string format_mode_str(mode_t m) {
    std::string s(9, '-');
    if (m & S_IRUSR) s[0] = 'r';
    if (m & S_IWUSR) s[1] = 'w';
    if (m & S_IXUSR) s[2] = 'x';
    if (m & S_IRGRP) s[3] = 'r';
    if (m & S_IWGRP) s[4] = 'w';
    if (m & S_IXGRP) s[5] = 'x';
    if (m & S_IROTH) s[6] = 'r';
    if (m & S_IWOTH) s[7] = 'w';
    if (m & S_IXOTH) s[8] = 'x';
    return s;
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
    if (!ok_st) st = lst;
    bool is_dir = ok_st && S_ISDIR(st.st_mode);
    std::string name = fs::path(path).filename().string();
    std::string kind = kind_from_name(name, is_dir);

    std::string sym_target;
    std::string sym_resolved;
    if (is_sym) {
        char link_buf[PATH_MAX];
        ssize_t n = readlink(path.c_str(), link_buf, sizeof(link_buf) - 1);
        if (n > 0) {
            link_buf[n] = '\0';
            sym_target = std::string(link_buf);
            char real_buf[PATH_MAX];
            if (realpath(path.c_str(), real_buf))
                sym_resolved = std::string(real_buf);
        }
    }

    struct passwd *pw = getpwuid(st.st_uid);
    std::string owner = pw ? pw->pw_name : std::to_string(st.st_uid);
    struct group *gr = getgrgid(st.st_gid);
    std::string grp = gr ? gr->gr_name : std::to_string(st.st_gid);
    mode_t perms = st.st_mode & 07777;
    char mode_buf[12];
    std::snprintf(mode_buf, sizeof(mode_buf), "%04o", perms);
    std::string mode_str = format_mode_str(st.st_mode);
    bool is_exec = !is_dir && ((st.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0);
    bool can_chmod = (st.st_uid == getuid() || getuid() == 0);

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
              << ",\"modeStr\":" << jstr(mode_str)
              << ",\"modeBits\":" << static_cast<int>(perms)
              << ",\"owner\":" << jstr(owner)
              << ",\"group\":" << jstr(grp)
              << ",\"isExecutable\":" << (is_exec ? "true" : "false")
              << ",\"canChmod\":" << (can_chmod ? "true" : "false")
              << ",\"isSymlink\":" << (is_sym ? "true" : "false")
              << ",\"symlinkTarget\":" << jstr(sym_target)
              << ",\"symlinkResolved\":" << jstr(sym_resolved)
              << ",\"symlinkBroken\":" << ((is_sym && !ok_st) ? "true" : "false")
              << ",\"meta\":" << extra
              << "}\n";
    return 0;
}

static int cmd_du_fuse_parallel(const std::string &path, int limit) {
    struct Row { std::string path; long long size; bool is_dir; };
    std::vector<Row> top_dirs;
    std::vector<Row> results;
    DIR *d = opendir(path.c_str());
    if (!d) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[]}\n";
        return 0;
    }
    struct dirent *ent;
    while ((ent = readdir(d)) != nullptr) {
        if (ent->d_name[0] == '.') continue;
        std::string nm(ent->d_name);
        if (nm == "Android") continue;
        std::string full = (path == "/" ? "" : path) + "/" + nm;
        struct stat st {};
        if (lstat(full.c_str(), &st) != 0) continue;
        if (S_ISDIR(st.st_mode)) {
            top_dirs.push_back({full, 0, true});
        } else if (S_ISREG(st.st_mode)) {
            results.push_back({full, static_cast<long long>(st.st_size), false});
        }
    }
    closedir(d);

    const auto global_deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(6500);
    std::atomic<size_t> next_idx{0};
    std::mutex res_mtx;
    const unsigned int nworkers = std::min<unsigned int>(6, std::max<unsigned int>(1, static_cast<unsigned int>(top_dirs.size())));
    std::vector<std::thread> pool;
    pool.reserve(nworkers);

    for (unsigned int w = 0; w < nworkers; ++w) {
        pool.emplace_back([&]() {
            while (true) {
                size_t idx = next_idx.fetch_add(1);
                if (idx >= top_dirs.size()) break;
                auto now = std::chrono::steady_clock::now();
                if (now >= global_deadline) break;
                auto dir_deadline = std::min(global_deadline, now + std::chrono::milliseconds(2500));
                long long total = 0;
                std::vector<std::string> stack;
                stack.push_back(top_dirs[idx].path);
                while (!stack.empty() && std::chrono::steady_clock::now() < dir_deadline) {
                    std::string cur = std::move(stack.back());
                    stack.pop_back();
                    DIR *sd = opendir(cur.c_str());
                    if (!sd) continue;
                    struct dirent *se;
                    while ((se = readdir(sd)) != nullptr) {
                        if (se->d_name[0] == '.' && (se->d_name[1] == '\0' || (se->d_name[1] == '.' && se->d_name[2] == '\0')))
                            continue;
                        std::string child = cur + "/" + se->d_name;
                        struct stat cst {};
                        if (lstat(child.c_str(), &cst) != 0) continue;
                        if (S_ISDIR(cst.st_mode)) {
                            stack.push_back(std::move(child));
                        } else if (S_ISREG(cst.st_mode)) {
                            total += static_cast<long long>(cst.st_size);
                        }
                    }
                    closedir(sd);
                }
                if (total > 0) {
                    std::lock_guard<std::mutex> lk(res_mtx);
                    results.push_back({top_dirs[idx].path, total, true});
                }
            }
        });
    }
    for (auto &t : pool) t.join();

    std::sort(results.begin(), results.end(), [](const Row &a, const Row &b) { return a.size > b.size; });
    if (static_cast<int>(results.size()) > limit) results.resize(limit);

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    for (size_t i = 0; i < results.size(); ++i) {
        if (i) std::cout << ",";
        std::string name = fs::path(results[i].path).filename().string();
        std::cout << "{\"path\":" << jstr(results[i].path)
                  << ",\"name\":" << jstr(name)
                  << ",\"size\":" << results[i].size
                  << ",\"isDir\":" << (results[i].is_dir ? "true" : "false")
                  << ",\"kind\":" << jstr(kind_from_name(name, results[i].is_dir)) << "}";
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_du(const std::string &raw_path, int limit) {
    std::string path = expand_path(raw_path);
    if (is_network_dir(path)) {
        return cmd_du_fuse_parallel(path, limit);
    }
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

// Recursive folder size for the Details panel. Breadth-first, so when the entry or
// time budget runs out what was counted is the shallow part of the tree (every level
// above the cut-off is whole); `complete` says whether the walk reached the bottom.
// Apparent sizes (st_size, like the listing), symlinks not followed, one filesystem.
static int cmd_dirsize(const std::string &raw_path, long long budget, int ms, int limit) {
    const std::string path = expand_path(raw_path);
    struct stat rst {};
    if (stat(path.c_str(), &rst) != 0 || !S_ISDIR(rst.st_mode)) {
        std::cout << "{\"ok\":false,\"error\":\"Not a folder\"}\n";
        return 0;
    }
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(ms);
    // Local folders read thousands of entries between two looks at the clock; over a
    // network one entry can be a round trip.
    const bool network = is_network_dir(path);
    struct Child { std::string name; long long size; bool is_dir; };
    std::vector<Child> children;   // direct entries; folders accumulate their subtree
    struct Node { std::string path; int child; };   // child: index in `children`, -1 = root
    std::vector<Node> level{{path, -1}};
    long long total = 0, files = 0, dirs = 0, seen = 0;
    std::unordered_set<unsigned long long> linked;   // inodes with nlink > 1, counted once (like du)
    int depth = 0;
    bool complete = true;

    while (!level.empty() && complete) {
        std::vector<Node> next;
        for (size_t li = 0; li < level.size(); ++li) {
            if (seen >= budget || ((network || (li & 31) == 0) && std::chrono::steady_clock::now() >= deadline)) {
                complete = false;
                break;
            }
            const Node &node = level[li];
            int fd = open(node.path.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
            if (fd < 0) continue;
            struct stat dst {};
            if (fstat(fd, &dst) != 0 || dst.st_dev != rst.st_dev) { close(fd); continue; }
            DIR *d = fdopendir(fd);
            if (!d) { close(fd); continue; }
            struct dirent *ent;
            while ((ent = readdir(d)) != nullptr) {
                const char *nm = ent->d_name;
                if (nm[0] == '.' && (nm[1] == '\0' || (nm[1] == '.' && nm[2] == '\0'))) continue;
                ++seen;
                if (network && (seen & 15) == 0 && std::chrono::steady_clock::now() >= deadline) {
                    complete = false;
                    break;
                }
                bool is_dir = ent->d_type == DT_DIR;
                bool is_reg = ent->d_type == DT_REG;
                long long sz = 0;
                if (ent->d_type == DT_UNKNOWN || ent->d_type == DT_REG) {
                    struct stat st {};
                    if (fstatat(dirfd(d), nm, &st, AT_SYMLINK_NOFOLLOW) != 0) continue;
                    is_dir = S_ISDIR(st.st_mode);
                    is_reg = S_ISREG(st.st_mode);
                    if (is_reg && (st.st_nlink <= 1 || linked.insert(static_cast<unsigned long long>(st.st_ino)).second))
                        sz = static_cast<long long>(st.st_size);
                }
                int owner = node.child;
                if (owner < 0) {
                    children.push_back({nm, sz, is_dir});
                    owner = static_cast<int>(children.size()) - 1;
                } else {
                    children[owner].size += sz;
                }
                if (is_dir) {
                    ++dirs;
                    next.push_back({node.path == "/" ? std::string("/") + nm : node.path + "/" + nm, owner});
                } else if (is_reg) {
                    ++files;
                    total += sz;
                }
            }
            closedir(d);
        }
        if (complete) ++depth;
        level.swap(next);
    }

    std::sort(children.begin(), children.end(), [](const Child &a, const Child &b) { return a.size > b.size; });
    if (limit >= 0 && static_cast<int>(children.size()) > limit) children.resize(limit);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"path\":" << jstr(path)
              << ",\"total\":" << total << ",\"files\":" << files << ",\"dirs\":" << dirs
              << ",\"entries\":" << seen << ",\"depth\":" << depth
              << ",\"complete\":" << (complete ? "true" : "false") << ",\"children\":[";
    for (size_t i = 0; i < children.size(); ++i) {
        if (i) std::cout << ",";
        const std::string full = (path == "/" ? "" : path) + "/" + children[i].name;
        std::cout << "{\"path\":" << jstr(full) << ",\"name\":" << jstr(children[i].name)
                  << ",\"size\":" << children[i].size
                  << ",\"isDir\":" << (children[i].is_dir ? "true" : "false")
                  << ",\"kind\":" << jstr(kind_from_name(children[i].name, children[i].is_dir)) << "}";
    }
    std::cout << "]}\n";
    return 0;
}

static std::unordered_map<std::string, std::string> parse_lsblk_line(const std::string &line) {
    std::unordered_map<std::string, std::string> kv;
    size_t i = 0, n = line.size();
    while (i < n) {
        while (i < n && line[i] == ' ') ++i;
        size_t kstart = i;
        while (i < n && line[i] != '=' && line[i] != ' ') ++i;
        if (i >= n || line[i] != '=') break;
        std::string key = line.substr(kstart, i - kstart);
        ++i; // skip '='
        std::string val;
        if (i < n && line[i] == '"') {
            ++i;
            while (i < n && line[i] != '"') {
                if (line[i] == '\\' && i + 1 < n) {
                    if (line[i + 1] == 'x' && i + 3 < n) {
                        auto hex = [](char c) -> int {
                            if (c >= '0' && c <= '9') return c - '0';
                            if (c >= 'a' && c <= 'f') return c - 'a' + 10;
                            if (c >= 'A' && c <= 'F') return c - 'A' + 10;
                            return -1;
                        };
                        int hi = hex(line[i + 2]), lo = hex(line[i + 3]);
                        if (hi >= 0 && lo >= 0) {
                            val.push_back(static_cast<char>((hi << 4) | lo));
                            i += 4;
                            continue;
                        }
                    }
                    val.push_back(line[i + 1]);
                    i += 2;
                } else {
                    val.push_back(line[i++]);
                }
            }
            if (i < n && line[i] == '"') ++i;
        }
        kv[std::move(key)] = std::move(val);
    }
    return kv;
}

static std::string parse_gvfs_label_and_uri(const std::string &nm, std::string &uri_out) {
    uri_out.clear();
    auto colon = nm.find(':');
    if (colon == std::string::npos) return nm;
    std::string scheme = nm.substr(0, colon);
    std::unordered_map<std::string, std::string> params;
    size_t pos = colon + 1;
    while (pos < nm.size()) {
        size_t comma = nm.find(',', pos);
        std::string part = (comma == std::string::npos) ? nm.substr(pos) : nm.substr(pos, comma - pos);
        auto eq = part.find('=');
        if (eq != std::string::npos) params[part.substr(0, eq)] = part.substr(eq + 1);
        if (comma == std::string::npos) break;
        pos = comma + 1;
    }
    if (scheme == "smb-share") {
        std::string srv = params["server"];
        std::string share = params["share"];
        std::string user = params["user"];
        uri_out = "smb://" + (user.empty() ? "" : (user + "@")) + srv + "/" + share;
        return share.empty() ? srv : (share + " (" + srv + ")");
    }
    if (scheme == "sftp") {
        std::string host = params["host"];
        std::string user = params["user"];
        std::string port = params["port"];
        uri_out = "sftp://" + (user.empty() ? "" : (user + "@")) + host + (port.empty() ? "" : (":" + port));
        return user.empty() ? host : (user + "@" + host);
    }
    if (scheme == "ftp" || scheme == "ftps" || scheme == "ftpis") {
        std::string host = params["host"];
        std::string user = params["user"];
        std::string port = params["port"];
        uri_out = scheme + "://" + (user.empty() ? "" : (user + "@")) + host + (port.empty() ? "" : (":" + port));
        std::string base = user.empty() ? host : (user + "@" + host);
        return port.empty() ? base : (base + ":" + port);
    }
    if (scheme == "mtp" || scheme == "gphoto2" || scheme == "afc") {
        std::string host = params["host"];
        if (!host.empty()) {
            uri_out = scheme + "://" + host + "/";
            std::string clean = url_decode(host);
            for (char &c : clean) if (c == '_') c = ' ';
            // Collapse leading duplicate vendor token (e.g. "SAMSUNG SAMSUNG Android ...")
            size_t sp1 = clean.find(' ');
            if (sp1 != std::string::npos) {
                std::string first = clean.substr(0, sp1);
                if (clean.size() > sp1 + 1 + first.size() &&
                    clean.compare(sp1 + 1, first.size(), first) == 0 &&
                    (clean.size() == sp1 + 1 + first.size() || clean[sp1 + 1 + first.size()] == ' ')) {
                    clean = clean.substr(sp1 + 1);
                }
            }
            return clean;
        }
    }
    return nm;
}

static std::string normalize_gvfs_uri(std::string u) {
    while (!u.empty() && (u.back() == '/' || u.back() == '\r' || u.back() == '\n' || u.back() == ' '))
        u.pop_back();
    return u;
}

static std::string find_gvfs_mountpoint_for_uri(const std::string &uri) {
    std::string target = normalize_gvfs_uri(uri);
    if (target.empty()) return "";
    std::string target_dec = url_decode(target);
    std::string gvfs_dir = "/run/user/" + std::to_string(getuid()) + "/gvfs";
    DIR *gd = opendir(gvfs_dir.c_str());
    if (!gd) return "";
    std::string found;
    struct dirent *ent;
    while ((ent = readdir(gd)) != nullptr) {
        if (ent->d_name[0] == '.') continue;
        std::string nm(ent->d_name);
        std::string u;
        parse_gvfs_label_and_uri(nm, u);
        std::string u_norm = normalize_gvfs_uri(u);
        if (!u_norm.empty() && (u_norm == target || url_decode(u_norm) == target_dec)) {
            found = gvfs_dir + "/" + nm;
            break;
        }
    }
    closedir(gd);
    return found;
}

static std::string fmt_storage_label(unsigned long long bytes) {
    char buf[64];
    if (bytes >= 1000ULL * 1000ULL * 1000ULL * 1000ULL) {
        std::snprintf(buf, sizeof(buf), "%.1f TB Storage", static_cast<double>(bytes) / 1e12);
    } else if (bytes >= 1000ULL * 1000ULL * 1000ULL) {
        unsigned long long gb = (bytes + 500000000ULL) / 1000000000ULL;
        std::snprintf(buf, sizeof(buf), "%llu GB Storage", gb);
    } else {
        unsigned long long mb = std::max(1ULL, (bytes + 500000ULL) / 1000000ULL);
        std::snprintf(buf, sizeof(buf), "%llu MB Storage", mb);
    }
    return std::string(buf);
}

static int cmd_roots() {
    struct BlkInfo {
        std::string name, pkname, path, type, fstype, label, partlabel, parttype, partflags, mountpoint, tran, model;
        std::string disk_dev, disk_model;
        unsigned long long size = 0, disk_size = 0;
        bool rm = false, hotplug = false, has_children = false;
    };
    std::vector<BlkInfo> blks;
    std::unordered_map<std::string, size_t> blk_by_name;
    std::unordered_map<std::string, size_t> blk_by_path;

    std::string lsblk_out;
    if (run_cmd({"lsblk", "-P", "-b", "-o", "NAME,PKNAME,PATH,TYPE,FSTYPE,LABEL,PARTLABEL,PARTTYPE,PARTFLAGS,MOUNTPOINT,SIZE,RM,HOTPLUG,TRAN,MODEL"}, lsblk_out) == 0) {
        std::istringstream iss(lsblk_out);
        std::string line;
        while (std::getline(iss, line)) {
            if (line.empty()) continue;
            auto kv = parse_lsblk_line(line);
            BlkInfo b;
            b.name = kv["NAME"];
            b.pkname = kv["PKNAME"];
            b.path = kv["PATH"];
            b.type = kv["TYPE"];
            b.fstype = kv["FSTYPE"];
            b.label = kv["LABEL"];
            b.partlabel = kv["PARTLABEL"];
            b.parttype = to_lower(kv["PARTTYPE"]);
            b.partflags = to_lower(kv["PARTFLAGS"]);
            b.mountpoint = kv["MOUNTPOINT"];
            b.tran = kv["TRAN"];
            b.model = kv["MODEL"];
            if (!kv["SIZE"].empty()) b.size = std::strtoull(kv["SIZE"].c_str(), nullptr, 10);
            b.rm = (kv["RM"] == "1");
            b.hotplug = (kv["HOTPLUG"] == "1");
            size_t idx = blks.size();
            blks.push_back(std::move(b));
            blk_by_name[blks[idx].name] = idx;
            if (!blks[idx].path.empty()) {
                blk_by_path[blks[idx].path] = idx;
                std::error_code ec;
                auto canon = fs::canonical(blks[idx].path, ec);
                if (!ec && !canon.empty()) blk_by_path[canon.string()] = idx;
            }
        }
        // Propagate parent disk attributes (model, tran, rm, hotplug) and root physical disk identity
        for (size_t idx = 0; idx < blks.size(); ++idx) {
            auto &b = blks[idx];
            if (!b.pkname.empty()) {
                auto it = blk_by_name.find(b.pkname);
                if (it != blk_by_name.end()) {
                    auto &parent = blks[it->second];
                    parent.has_children = true;
                    if (b.model.empty()) b.model = parent.model;
                    if (b.tran.empty()) b.tran = parent.tran;
                    if (parent.rm) b.rm = true;
                    if (parent.hotplug) b.hotplug = true;
                }
            }
            size_t cur = idx;
            for (int hop = 0; hop < 4 && !blks[cur].pkname.empty(); ++hop) {
                auto it = blk_by_name.find(blks[cur].pkname);
                if (it == blk_by_name.end() || it->second == cur) break;
                cur = it->second;
            }
            if (blks[cur].type == "disk") {
                b.disk_dev = blks[cur].path;
                b.disk_model = !blks[cur].model.empty() ? blks[cur].model : (!b.model.empty() ? b.model : blks[cur].path);
                b.disk_size = blks[cur].size;
            }
        }
    }

    struct Subvol {
        std::string id, subvol, label, mount, fs;
    };
    struct Mount {
        std::string id, dev, mount, fs, type, label, model, icon, uri, subvol;
        unsigned long long total = 0, used = 0, free = 0;
        bool removable = false, mounted = true, ejectable = false;
        std::vector<Subvol> subvolumes;
        std::string disk_dev, disk_model;
        unsigned long long disk_size = 0;
    };
    std::vector<Mount> mounts;
    std::unordered_set<std::string> seen_mounts;
    std::unordered_set<std::string> seen_devs;
    std::unordered_map<std::string, size_t> dev_to_mount_idx;

    static const std::unordered_set<std::string> real_fs = {
        "ext4","ext3","ext2","btrfs","bcachefs","xfs","zfs","jfs","reiserfs","nilfs2","ufs",
        "ntfs","ntfs3","ntfs-3g","fuseblk","fuse.ntfs","fuse.ntfs-3g",
        "vfat","exfat","fuse.exfat","fat32","fat","msdos","f2fs",
        "iso9660","udf","hfsplus","hfs","apfs","fuse.apfs","fuse.hfsplus",
        "cifs","smb3","smb","smbfs","nfs","nfs4","9p","virtiofs",
        "fuse.sshfs","fuse.rclone","fuse.gvfsd-fuse",
        "fuse.mergerfs","fuse.gocryptfs","fuse.cryfs","fuse.encfs","fuse.veracrypt",
        "fuse.davfs","fuse.curlftpfs","fuse.mtpfs","fuse.simple-mtpfs","fuse.jmtpfs","fuse.ifuse"
    };

    auto is_excluded_mount = [](const std::string &m, const std::string &fs_low) -> bool {
        if (m == "/") return false;
        if (m == "/home" && fs_low != "btrfs") return true;
        auto is_dir_or_sub = [&](const char *prefix) {
            size_t len = std::strlen(prefix);
            return m.rfind(prefix, 0) == 0 && (m.size() == len || m[len] == '/');
        };
        if (is_dir_or_sub("/boot") || is_dir_or_sub("/snap") || is_dir_or_sub("/nix") || is_dir_or_sub("/tmp"))
            return true;
        if (m.rfind("/var/", 0) == 0) {
            if (is_dir_or_sub("/var/mnt") || is_dir_or_sub("/var/media")) return false;
            return true;
        }
        return false;
    };

    auto extract_subvol = [](const std::string &opts) -> std::string {
        std::stringstream ss(opts);
        std::string tok;
        while (std::getline(ss, tok, ',')) {
            if (tok.rfind("subvol=", 0) == 0)
                return tok.substr(7);
        }
        return "";
    };

    auto subvol_label = [](const std::string &subvol, const std::string &mnt) -> std::string {
        std::string s = subvol;
        while (!s.empty() && s[0] == '/') s.erase(0, 1);
        if (!s.empty()) return s;
        if (mnt == "/") return "@";
        std::string base = fs::path(mnt).filename().string();
        return base.empty() ? mnt : base;
    };

    // 1. Parse /proc/mounts for all mounted local/network/fuse filesystems
    std::ifstream in("/proc/mounts");
    std::string line;
    while (std::getline(in, line)) {
        std::istringstream iss(line);
        std::string dev, mnt, fstype, opts;
        if (!(iss >> dev >> mnt >> fstype)) continue;
        iss >> opts;
        for (size_t pos = 0; (pos = mnt.find("\\040", pos)) != std::string::npos; )
            mnt.replace(pos, 4, " ");
        for (size_t pos = 0; (pos = mnt.find("\\011", pos)) != std::string::npos; )
            mnt.replace(pos, 4, "\t");
        std::string fs_low = to_lower(fstype);
        if (fs_low == "fuse.gvfsd-fuse") continue;
        if (!real_fs.count(fs_low)) continue;
        if (is_excluded_mount(mnt, fs_low)) continue;
        if (!seen_mounts.insert(mnt).second) continue;

        bool is_net_or_fuse = (fs_low == "cifs" || fs_low == "smb3" || fs_low == "smb" || fs_low == "smbfs" ||
                               fs_low == "nfs" || fs_low == "nfs4" || fs_low == "9p" || fs_low == "virtiofs" ||
                               fs_low.rfind("fuse.", 0) == 0);
        struct statvfs vfs {};
        unsigned long long total = 0, free_b = 0, used = 0;
        if (statvfs(mnt.c_str(), &vfs) == 0) {
            total = static_cast<unsigned long long>(vfs.f_blocks) * vfs.f_frsize;
            free_b = static_cast<unsigned long long>(vfs.f_bavail) * vfs.f_frsize;
            used = total > free_b ? (total - free_b) : 0;
        } else if (!is_net_or_fuse) {
            continue;
        }
        if (total == 0 && !is_net_or_fuse) continue;

        const BlkInfo *blk = nullptr;
        auto bit = blk_by_path.find(dev);
        if (bit != blk_by_path.end()) blk = &blks[bit->second];
        std::string canon_dev = dev;
        if (!dev.empty() && dev[0] == '/') {
            seen_devs.insert(dev);
            std::error_code ec;
            auto canon = fs::canonical(dev, ec);
            if (!ec && !canon.empty()) {
                canon_dev = canon.string();
                seen_devs.insert(canon_dev);
                if (!blk) {
                    auto bit2 = blk_by_path.find(canon_dev);
                    if (bit2 != blk_by_path.end()) blk = &blks[bit2->second];
                }
            }
        }

        std::string subvol = (fs_low == "btrfs") ? extract_subvol(opts) : "";

        // Group Btrfs subvolumes mounted from the same block device under one partition.
        // Other filesystems keep one entry per mountpoint (bind mounts stay visible).
        if (fs_low == "btrfs" && dev.rfind("/dev/", 0) == 0) {
            auto dit = dev_to_mount_idx.find(canon_dev);
            if (dit != dev_to_mount_idx.end()) {
                Mount &existing = mounts[dit->second];
                if (fs_low == "btrfs") {
                    existing.subvolumes.push_back({mnt, subvol, subvol_label(subvol, mnt), mnt, fstype});
                }
                if (mnt == "/" && existing.mount != "/") {
                    existing.id = "/";
                    existing.mount = "/";
                    existing.label = "System";
                    existing.icon = "hard_drive_2";
                    existing.subvol = subvol;
                }
                continue;
            }
        }

        bool removable = (mnt.rfind("/run/media/", 0) == 0 || mnt.rfind("/media/", 0) == 0 || mnt.rfind("/var/media/", 0) == 0);
        if (blk && (blk->rm || blk->hotplug || blk->tran == "usb" || blk->tran == "mmc")) removable = true;

        std::string type = "disk";
        std::string icon = "hard_drive_2";
        bool ejectable = removable;
        if (fs_low == "cifs" || fs_low == "smb3" || fs_low == "smb" || fs_low == "smbfs" ||
            fs_low == "nfs" || fs_low == "nfs4" || fs_low == "fuse.sshfs" ||
            fs_low == "fuse.davfs" || fs_low == "fuse.curlftpfs") {
            type = "network"; icon = "lan"; ejectable = true;
        } else if (fs_low == "fuse.rclone") {
            type = "cloud"; icon = "cloud"; ejectable = true;
        } else if (fs_low == "fuse.mtpfs" || fs_low == "fuse.simple-mtpfs" || fs_low == "fuse.jmtpfs" || fs_low == "fuse.ifuse") {
            type = "phone"; icon = "smartphone"; removable = true; ejectable = true;
        } else if (removable) {
            type = "external"; icon = "usb"; ejectable = true;
        } else if (mnt != "/") {
            icon = "hard_drive";
        }

        std::string label;
        if (mnt == "/") label = "System";
        else if (blk && !blk->label.empty()) label = blk->label;
        else label = fs::path(mnt).filename().string();

        std::string model = (blk && !blk->model.empty()) ? blk->model : dev;
        std::string fs_disp = (fstype == "fuseblk" && blk && !blk->fstype.empty()) ? blk->fstype : fstype;
        std::string open_mnt = mnt;
        if (fstype == "fuse.sshfs") {
            fs_disp = "SFTP";
            bool is_ii_tools = (dev == "ii-tools" || mnt.find("/ii-tools/") != std::string::npos);
            struct stat est {};
            std::string android_root = mnt + "/storage/emulated/0";
            bool has_android = (stat(android_root.c_str(), &est) == 0 && S_ISDIR(est.st_mode));
            if (has_android) open_mnt = android_root;
            if (is_ii_tools || has_android) {
                type = "phone";
                icon = "smartphone";
                removable = true;
                ejectable = true;
                // Apache SSHD on Android does not implement statvfs@openssh.com and reports a dummy 1000 GiB / 0 used.
                if (used == 0 && total == 1073741824000ULL) {
                    total = 0;
                    used = 0;
                    free_b = 0;
                }
            }
        }
        Mount m_entry{mnt, dev, open_mnt, fs_disp, type, label, model, icon, "", subvol, total, used, free_b, removable, true, ejectable, {},
                      blk ? blk->disk_dev : "", blk ? blk->disk_model : "", blk ? blk->disk_size : 0};
        if (fs_low == "btrfs") {
            m_entry.subvolumes.push_back({mnt, subvol, subvol_label(subvol, mnt), mnt, fstype});
        }
        if (fs_low == "btrfs" && dev.rfind("/dev/", 0) == 0) {
            dev_to_mount_idx[canon_dev] = mounts.size();
        }
        mounts.push_back(std::move(m_entry));
    }

    // 2. Add unmounted real partitions & removable drives from lsblk (excluding recovery/EFI/hidden)
    static const std::unordered_set<std::string> hidden_parttypes = {
        "0x27", "0x12", "0x17", "0x1b", "0x1c", "0x1e", "0xef",
        "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", // EFI System
        "e3c9e316-0b5c-4db8-817d-f92df00215ae", // Microsoft Reserved
        "de94bba4-06d1-4d40-a16a-bfd50179d6ac", // Windows Recovery
        "21686148-6449-6e6f-744e-656564454649"  // BIOS Boot
    };
    for (const auto &b : blks) {
        if (b.path.empty() || seen_devs.count(b.path)) continue;
        bool valid_type = (b.type == "part" || b.type == "crypt" || b.type == "lvm" || b.type == "md" ||
                           (b.type == "disk" && !b.has_children));
        if (!valid_type) continue;
        std::string fs_low = to_lower(b.fstype);
        if (fs_low.empty() || !real_fs.count(fs_low)) continue;
        if (b.name.rfind("zram", 0) == 0 || b.name.rfind("loop", 0) == 0) continue;
        if (!b.mountpoint.empty()) continue;
        if (b.size < 32ULL * 1024ULL * 1024ULL) continue;
        if (hidden_parttypes.count(b.parttype)) continue;
        std::string pl_low = to_lower(b.partlabel);
        if (pl_low.find("efi") != std::string::npos || pl_low.find("microsoft reserved") != std::string::npos ||
            pl_low.find("recovery") != std::string::npos) continue;

        bool removable = b.rm || b.hotplug || b.tran == "usb" || b.tran == "mmc";
        std::string type = removable ? "external" : "disk";
        std::string icon = removable ? "usb" : "hard_drive";
        std::string label = !b.label.empty() ? b.label
            : ((!b.partlabel.empty() && pl_low != "basic data partition") ? b.partlabel : fmt_storage_label(b.size));
        std::string model = !b.model.empty() ? b.model : b.path;
        mounts.push_back({"dev:" + b.path, b.path, "", b.fstype, type, label, model, icon, "", "", b.size, 0, 0, removable, false, false, {},
                          b.disk_dev, b.disk_model, b.disk_size});
    }

    // 3. Inspect GVFS mounts (/run/user/$UID/gvfs) for MTP/AFC phones / PTP cameras / SMB / SFTP / Google Drive
    // Also parse `gio mount -li` to get friendly names for mounted GVFS volumes and discover unmounted USB MTP/PTP/AFC devices.
    struct GioVol {
        std::string label;
        std::string uri;
        std::string scheme;
        bool mounted = false;
        bool can_mount = false;
    };
    std::vector<GioVol> gio_vols;
    std::unordered_map<std::string, std::string> uri_to_label;
    {
        std::string gio_out, gio_err;
        if (run_cmd_ex({"gio", "mount", "-li"}, "", gio_out, gio_err) == 0 && !gio_out.empty()) {
            std::istringstream gss(gio_out);
            std::string line;
            bool in_vol = false;
            GioVol cur;
            auto flush_vol = [&]() {
                if (!in_vol || cur.uri.empty()) return;
                std::string norm = normalize_gvfs_uri(cur.uri);
                if (!cur.label.empty()) uri_to_label[norm] = cur.label;
                if (cur.scheme == "mtp" || cur.scheme == "gphoto2" || cur.scheme == "afc") {
                    gio_vols.push_back(cur);
                }
            };
            while (std::getline(gss, line)) {
                size_t first = line.find_first_not_of(" \t");
                if (first == std::string::npos) continue;
                std::string trimmed = line.substr(first);
                if (trimmed.rfind("Drive(", 0) == 0) {
                    flush_vol();
                    in_vol = false;
                    cur = GioVol{};
                } else if (trimmed.rfind("Volume(", 0) == 0) {
                    flush_vol();
                    in_vol = true;
                    cur = GioVol{};
                    auto col = trimmed.find("): ");
                    if (col != std::string::npos) cur.label = trimmed.substr(col + 3);
                } else if (in_vol && trimmed.rfind("Mount(", 0) == 0) {
                    cur.mounted = true;
                } else if (in_vol && trimmed.rfind("activation_root=", 0) == 0) {
                    cur.uri = trimmed.substr(16);
                    auto sep = cur.uri.find("://");
                    if (sep != std::string::npos) cur.scheme = cur.uri.substr(0, sep);
                } else if (in_vol && trimmed == "can_mount=1") {
                    cur.can_mount = true;
                }
            }
            flush_vol();
        }
    }

    std::unordered_set<std::string> seen_gvfs_uris;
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
            std::string type = "network", icon = "lan", fs_label = "GVFS", uri;
            bool rem = false;
            std::string label = parse_gvfs_label_and_uri(nm, uri);
            if (!uri.empty()) {
                std::string norm = normalize_gvfs_uri(uri);
                seen_gvfs_uris.insert(norm);
                auto it = uri_to_label.find(norm);
                if (it != uri_to_label.end() && !it->second.empty()) label = it->second;
            }
            if (nm.rfind("mtp:", 0) == 0) { type = "phone"; icon = "smartphone"; fs_label = "MTP"; rem = true; }
            else if (nm.rfind("afc:", 0) == 0) { type = "phone"; icon = "smartphone"; fs_label = "AFC"; rem = true; }
            else if (nm.rfind("gphoto2:", 0) == 0) { type = "external"; icon = "photo_camera"; fs_label = "PTP"; rem = true; }
            else if (nm.rfind("google-drive:", 0) == 0) { type = "cloud"; icon = "cloud"; fs_label = "Cloud"; }
            else if (nm.rfind("smb-share:", 0) == 0) { fs_label = "SMB"; icon = "lan"; }
            else if (nm.rfind("ftp:", 0) == 0) { fs_label = "FTP"; icon = "dns"; }
            else if (nm.rfind("ftps:", 0) == 0 || nm.rfind("ftpis:", 0) == 0) { fs_label = "FTPS"; icon = "lock"; }
            else if (nm.rfind("sftp:", 0) == 0) {
                fs_label = "SFTP"; icon = "terminal";
                // Android SFTP devices (e.g. KDE Connect / SSHDroid): open internal storage directly
                struct stat est {};
                std::string android_root = mnt + "/storage/emulated/0";
                if (stat(android_root.c_str(), &est) == 0 && S_ISDIR(est.st_mode)) {
                    mnt = android_root;
                }
            }
            mounts.push_back({mnt, nm, mnt, fs_label, type, label, nm, icon, uri, "", total, used, free_b, rem, true, true, {}});
        }
        closedir(gd);
    }

    // 4. Add unmounted USB MTP / AFC / GPhoto2 devices discovered via `gio mount -li`
    for (const auto &v : gio_vols) {
        std::string norm = normalize_gvfs_uri(v.uri);
        if (norm.empty() || seen_gvfs_uris.count(norm)) continue;
        if (!v.can_mount && !v.mounted) continue;
        std::string type = (v.scheme == "gphoto2") ? "external" : "phone";
        std::string icon = (v.scheme == "gphoto2") ? "photo_camera" : "smartphone";
        std::string fs_label = (v.scheme == "mtp") ? "MTP" : (v.scheme == "afc" ? "AFC" : "PTP");
        std::string label = !v.label.empty() ? v.label : norm;
        mounts.push_back({v.uri, v.uri, "", fs_label, type, label, label, icon, v.uri, "", 0, 0, 0, true, false, false, {}});
    }

    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"roots\":[";
    for (size_t i = 0; i < mounts.size(); ++i) {
        auto m = mounts[i];
        if (m.subvolumes.size() > 1) {
            std::sort(m.subvolumes.begin(), m.subvolumes.end(), [](const Subvol &a, const Subvol &b) {
                auto rank = [](const std::string &p) -> int {
                    if (p == "/") return 0;
                    if (p == "/home") return 1;
                    return 2;
                };
                int ra = rank(a.mount), rb = rank(b.mount);
                if (ra != rb) return ra < rb;
                return a.mount < b.mount;
            });
        }
        if (i) std::cout << ",";
        std::cout << "{"
                  << "\"id\":" << jstr(m.id)
                  << ",\"type\":" << jstr(m.type)
                  << ",\"label\":" << jstr(m.label)
                  << ",\"model\":" << jstr(m.model)
                  << ",\"device\":" << jstr(m.dev)
                  << ",\"icon\":" << jstr(m.icon)
                  << ",\"total\":" << m.total
                  << ",\"used\":" << m.used
                  << ",\"free\":" << m.free
                  << ",\"fs\":" << jstr(m.fs)
                  << ",\"mount\":" << jstr(m.mount)
                  << ",\"uri\":" << jstr(m.uri)
                  << ",\"subvol\":" << jstr(m.subvol)
                  << ",\"mounted\":" << (m.mounted ? "true" : "false")
                  << ",\"removable\":" << (m.removable ? "true" : "false")
                  << ",\"ejectable\":" << (m.ejectable ? "true" : "false")
                  << ",\"diskDevice\":" << jstr(m.disk_dev)
                  << ",\"diskModel\":" << jstr(m.disk_model)
                  << ",\"diskSize\":" << m.disk_size
                  << ",\"subvolumes\":[";
        for (size_t j = 0; j < m.subvolumes.size(); ++j) {
            const auto &sv = m.subvolumes[j];
            if (j) std::cout << ",";
            std::cout << "{"
                      << "\"id\":" << jstr(sv.id)
                      << ",\"subvol\":" << jstr(sv.subvol)
                      << ",\"label\":" << jstr(sv.label)
                      << ",\"mount\":" << jstr(sv.mount)
                      << ",\"fs\":" << jstr(sv.fs)
                      << "}";
        }
        std::cout << "]}";
    }
    std::cout << "]}\n";
    return 0;
}

static std::string unescape_mount_path(std::string mnt) {
    for (size_t pos = 0; (pos = mnt.find("\\040", pos)) != std::string::npos; )
        mnt.replace(pos, 4, " ");
    for (size_t pos = 0; (pos = mnt.find("\\011", pos)) != std::string::npos; )
        mnt.replace(pos, 4, "\t");
    return mnt;
}

static std::string find_mountpoint_for_device(const std::string &device) {
    if (device.empty()) return "";
    std::error_code ec;
    std::string real_dev = device;
    auto canon = fs::canonical(device, ec);
    if (!ec && !canon.empty()) real_dev = canon.string();

    // 1. Check /proc/mounts directly (zero subprocesses, completely locale-independent)
    std::ifstream in("/proc/mounts");
    std::string line;
    while (std::getline(in, line)) {
        std::istringstream iss(line);
        std::string src, mnt, fstype;
        if (!(iss >> src >> mnt >> fstype)) continue;
        if (src == device || src == real_dev) {
            return unescape_mount_path(mnt);
        }
        if (!src.empty() && src[0] == '/') {
            std::error_code ec2;
            auto sc = fs::canonical(src, ec2);
            if (!ec2 && sc.string() == real_dev) {
                return unescape_mount_path(mnt);
            }
        }
    }

    // 2. Fallback to findmnt (handles dm/btrfs/bind mounts cleanly)
    std::string out, err;
    if (run_cmd_ex({"findmnt", "-n", "-o", "TARGET", "-S", real_dev}, "", out, err) == 0) {
        std::istringstream iss(out);
        std::string first;
        if (std::getline(iss, first)) {
            while (!first.empty() && (first.back() == '\r' || first.back() == '\n')) first.pop_back();
            if (!first.empty()) return first;
        }
    }

    // 3. Fallback to lsblk
    if (run_cmd_ex({"lsblk", "-dn", "-o", "MOUNTPOINT", real_dev}, "", out, err) == 0) {
        std::istringstream iss(out);
        std::string first;
        if (std::getline(iss, first)) {
            while (!first.empty() && (first.back() == '\r' || first.back() == '\n')) first.pop_back();
            if (!first.empty()) return first;
        }
    }
    return "";
}

static std::string trim_error_msg(std::string s) {
    while (!s.empty() && (s.back() == '\n' || s.back() == '\r' || s.back() == ' ')) s.pop_back();
    while (!s.empty() && (s.front() == '\n' || s.front() == '\r' || s.front() == ' ')) s.erase(s.begin());
    for (char &c : s) {
        if (c == '\n' || c == '\r') c = ' ';
    }
    return s;
}

static int cmd_mount_device(const std::string &device) {
    if (device.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"No device specified\"}\n";
        return 1;
    }

    // GVFS URI (e.g. mtp://..., gphoto2://..., afc://...)
    if (device.find("://") != std::string::npos) {
        std::string existing_gvfs = find_gvfs_mountpoint_for_uri(device);
        if (!existing_gvfs.empty()) {
            std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(existing_gvfs) << ",\"alreadyMounted\":true}\n";
            return 0;
        }
        std::string out, err;
        int rc = run_cmd_ex({"gio", "mount", device}, "", out, err);
        std::string mnt = find_gvfs_mountpoint_for_uri(device);
        for (int i = 0; mnt.empty() && i < 15; ++i) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
            mnt = find_gvfs_mountpoint_for_uri(device);
        }
        if (!mnt.empty()) {
            std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(mnt) << "}\n";
            return 0;
        }
        std::string detail = trim_error_msg(err);
        if (detail.empty()) detail = (rc == 0) ? "Mounted, but GVFS path did not appear" : ("Failed to mount " + device);
        std::cout << "{\"ok\":false,\"error\":" << jstr(detail) << "}\n";
        return 1;
    }

    // Already mounted? Return existing mountpoint immediately.
    std::string existing = find_mountpoint_for_device(device);
    if (!existing.empty()) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(existing) << ",\"alreadyMounted\":true}\n";
        return 0;
    }

    std::string out, err_udisks, err_gio, err_gdbus;

    // 1. Primary: udisksctl mount -b <device> (supports polkit interactive auth)
    int rc_u = run_cmd_ex({"udisksctl", "mount", "-b", device}, "", out, err_udisks);
    std::string mnt = find_mountpoint_for_device(device);
    if (mnt.empty() && rc_u == 0) {
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
        mnt = find_mountpoint_for_device(device);
    }
    if (mnt.empty() && rc_u == 0) {
        // Fallback stdout parse (English locale) if /proc/mounts didn't reflect it yet
        auto pos = out.find(" at ");
        if (pos != std::string::npos) {
            mnt = out.substr(pos + 4);
            while (!mnt.empty() && (mnt.back() == '\n' || mnt.back() == '\r' || mnt.back() == '.' || mnt.back() == ' '))
                mnt.pop_back();
        }
    }
    if (!mnt.empty()) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(mnt) << "}\n";
        return 0;
    }

    // 2. Fallback: gio mount -d <device> (GVFS UDisks2 volume monitor)
    int rc_g = run_cmd_ex({"gio", "mount", "-d", device}, "", out, err_gio);
    mnt = find_mountpoint_for_device(device);
    if (mnt.empty() && rc_g == 0) {
        std::this_thread::sleep_for(std::chrono::milliseconds(150));
        mnt = find_mountpoint_for_device(device);
    }
    if (!mnt.empty()) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(mnt) << "}\n";
        return 0;
    }

    // 3. Fallback: direct UDisks2 D-Bus Filesystem.Mount (same call Dolphin/Solid makes)
    std::error_code ec;
    std::string real_dev = device;
    auto canon = fs::canonical(device, ec);
    if (!ec && !canon.empty()) real_dev = canon.string();
    if (real_dev.rfind("/dev/", 0) == 0) {
        std::string dev_base = fs::path(real_dev).filename().string();
        bool safe_base = !dev_base.empty();
        for (char c : dev_base) {
            if (!std::isalnum(static_cast<unsigned char>(c)) && c != '_' && c != '-') {
                safe_base = false;
                break;
            }
        }
        if (safe_base) {
            std::string obj_path = "/org/freedesktop/UDisks2/block_devices/" + dev_base;
            int rc_d = run_cmd_ex({
                "gdbus", "call", "--system",
                "--dest", "org.freedesktop.UDisks2",
                "--object-path", obj_path,
                "--method", "org.freedesktop.UDisks2.Filesystem.Mount",
                "{}"
            }, "", out, err_gdbus);
            mnt = find_mountpoint_for_device(device);
            if (mnt.empty() && rc_d == 0) {
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
                mnt = find_mountpoint_for_device(device);
            }
            if (!mnt.empty()) {
                std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mount\":" << jstr(mnt) << "}\n";
                return 0;
            }
        }
    }

    // Pick the most informative real error message
    std::string detail;
    if (rc_u != 127 && !trim_error_msg(err_udisks).empty()) detail = trim_error_msg(err_udisks);
    else if (rc_g != 127 && !trim_error_msg(err_gio).empty()) detail = trim_error_msg(err_gio);
    else if (!trim_error_msg(err_gdbus).empty()) detail = trim_error_msg(err_gdbus);
    else detail = "Failed to mount " + device;

    std::cout << "{\"ok\":false,\"error\":" << jstr(detail) << "}\n";
    return 1;
}

static int cmd_eject(const std::string &mount_or_dev) {
    std::string out, err;
    if (mount_or_dev.rfind("/dev/", 0) == 0) {
        if (run_cmd_ex({"udisksctl", "unmount", "-b", mount_or_dev, "--no-user-interaction"}, "", out, err) == 0) {
            std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
            return 0;
        }
    }
    if (run_cmd_ex({"gio", "mount", "-u", mount_or_dev}, "", out, err) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    std::string err2;
    if (run_cmd_ex({"udisksctl", "unmount", "-b", mount_or_dev, "--no-user-interaction"}, "", out, err2) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    std::string detail = !err.empty() ? err : err2;
    while (!detail.empty() && (detail.back() == '\n' || detail.back() == '\r')) detail.pop_back();
    // Friendly busy-device diagnostics if target is in use
    std::string busy_procs;
    if (detail.find("busy") != std::string::npos || detail.find("Target is busy") != std::string::npos ||
        detail.find("in use") != std::string::npos) {
        std::string lout, lerr;
        if (run_cmd_ex({"fuser", "-m", "-v", mount_or_dev}, "", lout, lerr) == 0 || !lout.empty()) {
            std::string raw = !lout.empty() ? lout : lerr;
            if (raw.size() > 240) raw = raw.substr(0, 240);
            busy_procs = raw;
        }
    }
    std::string msg = detail.empty() ? "Failed to eject mount" : detail;
    std::cout << "{\"ok\":false,\"error\":" << jstr(msg)
              << ",\"busy\":" << (busy_procs.empty() ? "false" : "true")
              << ",\"busyDetail\":" << jstr(busy_procs) << "}\n";
    return 1;
}

static int cmd_compress(const std::string &paths_json, const std::string &dest) {
    auto raw_paths = parse_json_string_array(paths_json);
    if (raw_paths.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"No paths provided\"}\n";
        return 1;
    }
    std::error_code ec;
    fs::path out_path = fs::absolute(expand_path(dest), ec);
    if (ec) out_path = fs::path(expand_path(dest));

    std::vector<fs::path> abs_paths;
    abs_paths.reserve(raw_paths.size());
    for (const auto &p : raw_paths) {
        fs::path ap = fs::absolute(expand_path(p), ec);
        if (ec) { ec.clear(); ap = fs::path(expand_path(p)); }
        abs_paths.push_back(ap.lexically_normal());
    }

    // Find common parent directory so archives store clean relative paths (never home/user/...)
    fs::path base_dir = abs_paths[0].parent_path();
    if (base_dir.empty()) base_dir = "/";
    for (size_t i = 1; i < abs_paths.size(); ++i) {
        fs::path cur = abs_paths[i].parent_path();
        while (!base_dir.empty() && base_dir != base_dir.root_path()) {
            std::string b = base_dir.string();
            std::string c = cur.string();
            if (c == b || c.rfind(b == "/" ? "/" : (b + "/"), 0) == 0)
                break;
            base_dir = base_dir.parent_path();
        }
    }
    if (base_dir.empty()) base_dir = "/";

    std::vector<std::string> rels;
    for (const auto &ap : abs_paths) {
        fs::path rel = ap.lexically_relative(base_dir);
        std::string rs = rel.string();
        if (rs.empty() || rs == ".") rs = ap.filename().string();
        rels.push_back(rs);
    }

    std::string lower = to_lower(out_path.string());
    std::vector<std::string> args;
    if (lower.size() >= 7 && lower.compare(lower.size() - 7, 7, ".tar.gz") == 0 ||
        (lower.size() >= 4 && lower.compare(lower.size() - 4, 4, ".tgz") == 0)) {
        args = {"tar", "-czf", out_path.string()};
    } else if ((lower.size() >= 7 && lower.compare(lower.size() - 7, 7, ".tar.xz") == 0) ||
               (lower.size() >= 4 && lower.compare(lower.size() - 4, 4, ".txz") == 0)) {
        args = {"tar", "-cJf", out_path.string()};
    } else if (lower.size() >= 8 && lower.compare(lower.size() - 8, 8, ".tar.zst") == 0) {
        args = {"tar", "--zstd", "-cf", out_path.string()};
    } else if (lower.size() >= 3 && lower.compare(lower.size() - 3, 3, ".7z") == 0) {
        args = {"7z", "a", "-y", out_path.string()};
    } else {
        args = {"zip", "-r", "-q", out_path.string()};
    }
    for (const auto &r : rels) args.push_back(r);

    // Remove stale target archive so we create a fresh archive cleanly
    fs::remove(out_path, ec);
    std::string out, err;
    if (run_cmd_ex(args, base_dir.string(), out, err) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"dest\":" << jstr(out_path.string()) << "}\n";
        return 0;
    }
    std::string msg = err.empty() ? "Archive creation failed" : err;
    while (!msg.empty() && (msg.back() == '\n' || msg.back() == '\r')) msg.pop_back();
    std::cout << "{\"ok\":false,\"error\":" << jstr(msg) << "}\n";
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

static bool has_suffix(const std::string &s, const std::string &suf) {
    return s.size() >= suf.size() && s.compare(s.size() - suf.size(), suf.size(), suf) == 0;
}

static int cmd_chmod(const std::string &raw_path, const std::string &mode_s) {
    std::string path = expand_path(raw_path);
    if (path.empty() || mode_s.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"Missing path or mode\"}\n";
        return 1;
    }
    char *endp = nullptr;
    unsigned long val = std::strtoul(mode_s.c_str(), &endp, 8);
    if (!endp || *endp != '\0' || val > 07777) {
        std::cout << "{\"ok\":false,\"error\":\"Invalid octal mode\"}\n";
        return 1;
    }
    if (::chmod(path.c_str(), static_cast<mode_t>(val)) != 0) {
        std::cout << "{\"ok\":false,\"error\":" << jstr(std::strerror(errno)) << "}\n";
        return 1;
    }
    struct stat st {};
    if (stat(path.c_str(), &st) != 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    mode_t perms = st.st_mode & 07777;
    char mode_buf[12];
    std::snprintf(mode_buf, sizeof(mode_buf), "%04o", perms);
    bool is_exec = !S_ISDIR(st.st_mode) && ((st.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"mode\":" << jstr(mode_buf)
              << ",\"modeStr\":" << jstr(format_mode_str(st.st_mode))
              << ",\"modeBits\":" << static_cast<int>(perms)
              << ",\"isExecutable\":" << (is_exec ? "true" : "false") << "}\n";
    return 0;
}

static int cmd_checksum(const std::string &raw_path) {
    std::string path = expand_path(raw_path);
    struct stat st {};
    if (stat(path.c_str(), &st) != 0 || S_ISDIR(st.st_mode)) {
        std::cout << "{\"ok\":false,\"error\":\"Not a readable file\"}\n";
        return 1;
    }
    auto run_hash = [&](const std::string &tool) -> std::string {
        std::string out, err;
        if (run_cmd_ex({tool, path}, "", out, err) == 0 && !out.empty()) {
            auto sp = out.find_first_of(" \t\r\n");
            return sp == std::string::npos ? out : out.substr(0, sp);
        }
        return "";
    };
    std::string sha256 = run_hash("sha256sum");
    std::string md5 = run_hash("md5sum");
    if (sha256.empty() && md5.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"Failed to compute checksum\"}\n";
        return 1;
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"path\":" << jstr(path)
              << ",\"sha256\":" << jstr(sha256)
              << ",\"md5\":" << jstr(md5) << "}\n";
    return 0;
}

static int cmd_archive_list(const std::string &raw_path) {
    std::string path = expand_path(raw_path);
    std::string lower = to_lower(path);
    std::string out, err;
    int rc = 127;

    bool is_tar = has_suffix(lower, ".tar") || has_suffix(lower, ".tar.gz") || has_suffix(lower, ".tgz") ||
        has_suffix(lower, ".tar.bz2") || has_suffix(lower, ".tbz2") || has_suffix(lower, ".tbz") ||
        has_suffix(lower, ".tar.xz") || has_suffix(lower, ".txz") ||
        has_suffix(lower, ".tar.zst") || has_suffix(lower, ".tzst");

    std::vector<std::string> entries;
    if (is_tar) {
        rc = run_cmd_ex({"tar", "-tf", path}, "", out, err);
        if (rc != 0) rc = run_cmd_ex({"bsdtar", "-tf", path}, "", out, err);
        if (rc == 0) {
            std::istringstream iss(out);
            std::string line;
            while (std::getline(iss, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (!line.empty()) entries.push_back(line);
            }
        }
    } else if (has_suffix(lower, ".zip") || has_suffix(lower, ".jar") || has_suffix(lower, ".apk") || has_suffix(lower, ".cbz")) {
        rc = run_cmd_ex({"unzip", "-Z1", path}, "", out, err);
        if (rc != 0) rc = run_cmd_ex({"bsdtar", "-tf", path}, "", out, err);
        if (rc == 0) {
            std::istringstream iss(out);
            std::string line;
            while (std::getline(iss, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (!line.empty()) entries.push_back(line);
            }
        }
    }
    if (entries.empty()) {
        // Fallback: 7z l -slt (works for .7z, .zip, .rar, .tar, .iso, etc.)
        rc = run_cmd_ex({"7z", "l", "-slt", path}, "", out, err);
        if (rc == 0) {
            std::istringstream iss(out);
            std::string line;
            bool in_list = false;
            while (std::getline(iss, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (line == "----------") { in_list = true; continue; }
                if (in_list && line.rfind("Path = ", 0) == 0) {
                    entries.push_back(line.substr(7));
                }
            }
        }
    }
    if (entries.empty() && (has_suffix(lower, ".rar") || has_suffix(lower, ".cbr"))) {
        rc = run_cmd_ex({"unrar", "lb", path}, "", out, err);
        if (rc == 0) {
            std::istringstream iss(out);
            std::string line;
            while (std::getline(iss, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (!line.empty()) entries.push_back(line);
            }
        }
    }

    if (rc != 0 && entries.empty()) {
        std::string msg = err.empty() ? "Could not list archive contents" : err;
        while (!msg.empty() && (msg.back() == '\n' || msg.back() == '\r')) msg.pop_back();
        std::cout << "{\"ok\":false,\"error\":" << jstr(msg) << "}\n";
        return 1;
    }

    size_t total = entries.size();
    size_t cap = std::min<size_t>(total, 500);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"path\":" << jstr(path)
              << ",\"totalCount\":" << total << ",\"entries\":[";
    for (size_t i = 0; i < cap; ++i) {
        if (i) std::cout << ",";
        const std::string &e = entries[i];
        bool is_d = (!e.empty() && e.back() == '/');
        std::cout << "{\"name\":" << jstr(e) << ",\"isDir\":" << (is_d ? "true" : "false") << "}";
    }
    std::cout << "]}\n";
    return 0;
}

static int cmd_mount_iso(const std::string &raw_path) {
    std::string path = expand_path(raw_path);
    std::string out, err;
    if (run_cmd_ex({"udisksctl", "loop-setup", "-r", "-f", path, "--no-user-interaction"}, "", out, err) != 0) {
        std::string msg = err.empty() ? "Failed to attach ISO loop device" : err;
        while (!msg.empty() && (msg.back() == '\n' || msg.back() == '\r')) msg.pop_back();
        std::cout << "{\"ok\":false,\"error\":" << jstr(msg) << "}\n";
        return 1;
    }
    // Parse: "Mapped file ... as /dev/loop0."
    std::string dev;
    auto pos = out.find("/dev/loop");
    if (pos != std::string::npos) {
        size_t end = pos;
        while (end < out.size() && (std::isalnum(static_cast<unsigned char>(out[end])) || out[end] == '/'))
            end++;
        dev = out.substr(pos, end - pos);
    }
    if (dev.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"Could not determine loop device\"}\n";
        return 1;
    }
    // Wait briefly for udev/udisks to probe filesystem, then mount if not auto-mounted
    std::this_thread::sleep_for(std::chrono::milliseconds(250));
    std::string mout, merr;
    std::string mnt;
    if (run_cmd_ex({"udisksctl", "mount", "-b", dev, "--no-user-interaction"}, "", mout, merr) == 0) {
        auto mpos = mout.find(" at ");
        if (mpos != std::string::npos) {
            mnt = mout.substr(mpos + 4);
            while (!mnt.empty() && (mnt.back() == '\n' || mnt.back() == '\r' || mnt.back() == '.' || mnt.back() == ' '))
                mnt.pop_back();
        }
    } else {
        // Check if already auto-mounted by desktop
        std::string iout, ierr;
        if (run_cmd_ex({"lsblk", "-no", "MOUNTPOINT", dev}, "", iout, ierr) == 0) {
            std::istringstream iss(iout);
            std::string l;
            while (std::getline(iss, l)) {
                if (!l.empty() && l[0] == '/') { mnt = l; break; }
            }
        }
    }
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"device\":" << jstr(dev)
              << ",\"mount\":" << jstr(mnt) << "}\n";
    return 0;
}

static int cmd_unmount_iso(const std::string &dev) {
    if (dev.empty()) {
        std::cout << "{\"ok\":false,\"error\":\"No loop device specified\"}\n";
        return 1;
    }
    std::string out, err;
    run_cmd_ex({"udisksctl", "unmount", "-b", dev, "--no-user-interaction"}, "", out, err);
    if (run_cmd_ex({"udisksctl", "loop-delete", "-b", dev, "--no-user-interaction"}, "", out, err) == 0) {
        std::cout << "{\"ok\":true,\"backend\":\"cpp\"}\n";
        return 0;
    }
    std::string msg = err.empty() ? "Failed to detach ISO loop device" : err;
    while (!msg.empty() && (msg.back() == '\n' || msg.back() == '\r')) msg.pop_back();
    std::cout << "{\"ok\":false,\"error\":" << jstr(msg) << "}\n";
    return 1;
}

static int cmd_complete(const std::string &raw_prefix) {
    std::string prefix = expand_path(raw_prefix);
    if (prefix.empty()) prefix = home_dir() + "/";
    fs::path dir_path;
    std::string stem;
    if (!prefix.empty() && prefix.back() == '/') {
        dir_path = fs::path(prefix);
        stem = "";
    } else {
        fs::path p(prefix);
        dir_path = p.parent_path();
        if (dir_path.empty()) dir_path = "/";
        stem = p.filename().string();
    }
    std::string stem_low = to_lower(stem);
    bool show_hidden = !stem.empty() && stem[0] == '.';
    std::vector<std::string> matches;
    std::error_code ec;
    if (fs::is_directory(dir_path, ec)) {
        for (const auto &ent : fs::directory_iterator(dir_path, fs::directory_options::skip_permission_denied, ec)) {
            if (!ent.is_directory(ec)) continue;
            std::string nm = ent.path().filename().string();
            if (!show_hidden && !nm.empty() && nm[0] == '.') continue;
            if (!stem_low.empty()) {
                std::string nlow = to_lower(nm);
                if (nlow.rfind(stem_low, 0) != 0) continue;
            }
            std::string full = ent.path().string();
            if (full.empty() || full.back() != '/') full += "/";
            matches.push_back(full);
            if (matches.size() >= 24) break;
        }
    }
    std::sort(matches.begin(), matches.end());
    if (matches.size() > 16) matches.resize(16);
    std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"items\":[";
    for (size_t i = 0; i < matches.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << jstr(matches[i]);
    }
    std::cout << "]}\n";
    return 0;
}

static std::vector<std::string> split_nul(const std::string &s) {
    std::vector<std::string> out;
    for (size_t at = 0; at < s.size();) {
        const size_t end = std::min(s.find('\0', at), s.size());
        out.push_back(s.substr(at, end - at));
        at = end + 1;
    }
    return out;
}

// Git state of each direct entry of a folder, keyed by path. Ignored entries have none.
static int cmd_git_status(const std::string &raw_path) {
    // Weakest first: a folder shows the strongest state of what it holds.
    enum State { Committed, Untracked, Added, Staged, Modified, Conflict };
    static const char *const names[] = {"committed", "untracked", "added", "staged", "modified", "conflict"};

    const std::string path = expand_path(raw_path);
    const size_t cap = 64 * 1024 * 1024;
    std::string where, status, tree, err;
    // Runs on every folder opened, so a downloaded repository must not get to start its fsmonitor.
    if (run_cmd_ex({"git", "rev-parse", "--absolute-git-dir", "--show-prefix"}, path, where, err) != 0 ||
        run_cmd_ex({"git", "--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain", "-z",
                    "--no-renames", "--untracked-files=normal", "--", "."}, path, status, err, "", cap) != 0) {
        std::cout << "{\"ok\":true,\"gitDir\":\"\",\"states\":{}}\n";
        return 0;
    }
    if (!where.empty() && where.back() == '\n') where.pop_back();
    const size_t eol = where.find('\n');
    const std::string git_dir = where.substr(0, eol), prefix = where.substr(eol + 1);

    // Fails before the first commit: nothing is committed then.
    run_cmd_ex({"git", "ls-tree", "-z", "--name-only", "HEAD"}, path, tree, err, "", cap);
    std::map<std::string, State> states;
    for (const auto &name : split_nul(tree)) states[name] = Committed;
    const auto committed = states;

    for (const auto &record : split_nul(status)) {
        // An untracked folder is reported as itself, also from within.
        if (record.compare(3, prefix.size(), prefix) != 0 || record.size() == 3 + prefix.size()) continue;
        const std::string file = record.substr(3 + prefix.size());
        const size_t slash = file.find('/');
        const std::string name = file.substr(0, slash);
        const bool inside = slash != std::string::npos && slash + 1 < file.size();
        const std::string xy = record.substr(0, 2);
        State state = Staged;
        if (xy.find('U') != std::string::npos || xy == "AA" || xy == "DD") state = Conflict;
        else if (xy == "??") state = Untracked;
        else if (std::strchr("MDT", xy[1])) state = Modified;
        else if (xy.find('A') != std::string::npos && !(inside && committed.count(name))) state = Added;
        auto it = states.emplace(name, state).first;
        it->second = std::max(it->second, state);
    }

    const std::string base = path == "/" ? path : path + "/";
    std::cout << "{\"ok\":true,\"gitDir\":" << jstr(git_dir) << ",\"states\":{";
    bool first = true;
    for (const auto &[name, state] : states) {
        if (!first) std::cout << ",";
        first = false;
        std::cout << jstr(base + name) << ":\"" << names[state] << "\"";
    }
    std::cout << "}}\n";
    return 0;
}

static int cmd_watch(const std::string &raw_path) {
    int fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (fd < 0) {
        std::cout << "{\"ok\":false,\"error\":\"inotify_init1 failed\"}\n" << std::flush;
        return 1;
    }
    uint32_t mask = IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO |
                    IN_CLOSE_WRITE | IN_ATTRIB | IN_DELETE_SELF | IN_MOVE_SELF;
    std::vector<int> wds;
    std::string emit_path = raw_path;

    if (raw_path == "trash") {
        auto roots = discover_trash_dirs();
        for (const auto &tr : roots) {
            for (const auto &sub : {"", "/info", "/files"}) {
                std::string p = tr.base_dir + sub;
                int wd = inotify_add_watch(fd, p.c_str(), mask);
                if (wd >= 0) wds.push_back(wd);
            }
        }
        if (wds.empty()) {
            close(fd);
            std::cout << "{\"ok\":false,\"error\":\"no trash directories to watch\"}\n" << std::flush;
            return 1;
        }
    } else {
        std::string path = expand_path(raw_path);
        emit_path = path;
        int wd = inotify_add_watch(fd, path.c_str(), mask);
        if (wd < 0) {
            close(fd);
            std::cout << "{\"ok\":false,\"error\":" << jstr(std::strerror(errno)) << "}\n" << std::flush;
            return 1;
        }
        wds.push_back(wd);
    }

    struct pollfd fds[2];
    fds[0].fd = fd;
    fds[0].events = POLLIN;
    fds[1].fd = STDIN_FILENO;
    fds[1].events = POLLIN | POLLHUP | POLLERR;

    bool dirty = false;
    auto last_event = std::chrono::steady_clock::now();
    char buf[4096] __attribute__((aligned(__alignof__(struct inotify_event))));

    while (true) {
        int timeout_ms = dirty ? 250 : 2000;
        int ret = poll(fds, 2, timeout_ms);
        if (ret < 0) {
            if (errno == EINTR) continue;
            break;
        }
        // Exit immediately if parent closes stdin or writes anything ("stop")
        if (fds[1].revents & (POLLHUP | POLLERR | POLLNVAL))
            break;
        if (fds[1].revents & POLLIN) {
            char tmp[64];
            ssize_t r = read(STDIN_FILENO, tmp, sizeof(tmp));
            if (r <= 0) break;
            std::string cmd(tmp, static_cast<size_t>(r));
            if (cmd.find("stop") != std::string::npos || cmd.find("quit") != std::string::npos)
                break;
        }
        if (fds[0].revents & POLLIN) {
            while (true) {
                ssize_t len = read(fd, buf, sizeof(buf));
                if (len <= 0) break;
                dirty = true;
                last_event = std::chrono::steady_clock::now();
            }
        }
        if (dirty) {
            auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - last_event).count();
            if (elapsed >= 240) {
                dirty = false;
                std::cout << "{\"event\":\"changed\",\"path\":" << jstr(emit_path) << "}\n" << std::flush;
            }
        }
    }
    for (int wd : wds) inotify_rm_watch(fd, wd);
    close(fd);
    return 0;
}

static int cmd_batch_rename(const std::string &pairs_json) {
    // Expects flat alternating array: [from1, to1, from2, to2, ...]
    auto flat = parse_json_string_array(pairs_json);
    if (flat.size() < 2 || (flat.size() % 2) != 0) {
        std::cout << "{\"ok\":false,\"error\":\"Invalid rename pairs\"}\n";
        return 1;
    }
    struct Pair { fs::path src; fs::path dst; fs::path tmp; };
    std::vector<Pair> pairs;
    std::string pid_tag = std::to_string(getpid()) + "-" + std::to_string(std::time(nullptr));
    for (size_t i = 0; i < flat.size(); i += 2) {
        fs::path s(expand_path(flat[i]));
        fs::path d(expand_path(flat[i + 1]));
        if (s == d) continue;
        fs::path t = s.parent_path() / (".fm-br-" + pid_tag + "-" + std::to_string(i / 2));
        pairs.push_back({s, d, t});
    }
    // Phase 1: move sources to unique temp names to avoid A->B, B->A collisions
    std::vector<Pair> staged;
    std::vector<std::string> errs;
    std::error_code ec;
    for (auto &p : pairs) {
        ec.clear();
        fs::rename(p.src, p.tmp, ec);
        if (ec) {
            errs.push_back(p.src.filename().string() + ": " + ec.message());
        } else {
            staged.push_back(p);
        }
    }
    // Phase 2: move temp names to final destinations
    std::vector<std::pair<std::string, std::string>> done;
    for (auto &p : staged) {
        ec.clear();
        fs::rename(p.tmp, p.dst, ec);
        if (ec) {
            errs.push_back(p.dst.filename().string() + ": " + ec.message());
            std::error_code rec;
            fs::rename(p.tmp, p.src, rec);
        } else {
            done.push_back({p.src.string(), p.dst.string()});
        }
    }
    std::cout << "{\"ok\":" << (done.empty() && !errs.empty() ? "false" : "true")
              << ",\"backend\":\"cpp\",\"count\":" << done.size() << ",\"renamed\":[";
    for (size_t i = 0; i < done.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << "{\"from\":" << jstr(done[i].first) << ",\"to\":" << jstr(done[i].second) << "}";
    }
    std::cout << "],\"errors\":[";
    for (size_t i = 0; i < errs.size(); ++i) {
        if (i) std::cout << ",";
        std::cout << jstr(errs[i]);
    }
    std::cout << "]}\n";
    return (done.empty() && !errs.empty()) ? 1 : 0;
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
        std::cout << "{\"ok\":true,\"backend\":\"cpp\",\"version\":2}\n";
        return 0;
    }
    if (cmd == "list") {
        return cmd_list(arg_val("--path", home_dir()), arg_val("--hidden", "0") == "1", arg_val("--stream", "0") == "1",
                        arg_val("--snapshot", "0") == "1", arg_val("--rev", ""));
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
    if (cmd == "batch-rename") return cmd_batch_rename(arg_val("--pairs-json", "[]"));
    if (cmd == "meta") return cmd_meta(arg_val("--path", ""));
    if (cmd == "chmod") return cmd_chmod(arg_val("--path", ""), arg_val("--mode", ""));
    if (cmd == "checksum") return cmd_checksum(arg_val("--path", ""));
    if (cmd == "archive-list") return cmd_archive_list(arg_val("--path", ""));
    if (cmd == "mount-iso") return cmd_mount_iso(arg_val("--path", ""));
    if (cmd == "unmount-iso") return cmd_unmount_iso(arg_val("--device", ""));
    if (cmd == "complete") return cmd_complete(arg_val("--prefix", ""));
    if (cmd == "watch") return cmd_watch(arg_val("--path", home_dir()));
    if (cmd == "git-status") return cmd_git_status(arg_val("--path", home_dir()));
    if (cmd == "dirsize") return cmd_dirsize(arg_val("--path", home_dir()), std::atoll(arg_val("--budget", "200000").c_str()),
                                             std::atoi(arg_val("--ms", "1500").c_str()), std::atoi(arg_val("--limit", "8").c_str()));
    if (cmd == "du") return cmd_du(arg_val("--path", home_dir()), std::atoi(arg_val("--limit", "6").c_str()));
    if (cmd == "mount-device") return cmd_mount_device(arg_val("--device", ""));
    if (cmd == "eject") return cmd_eject(arg_val("--mount", ""));
    if (cmd == "compress") return cmd_compress(arg_val("--paths-json", "[]"), arg_val("--dest", ""));
    if (cmd == "move") return cmd_transfer_op(arg_val("--paths-json", "[]"), arg_val("--dest", ""), false);
    if (cmd == "copy") return cmd_transfer_op(arg_val("--paths-json", "[]"), arg_val("--dest", ""), true);

    std::cout << "{\"ok\":false,\"error\":" << jstr("Unknown command: " + cmd) << "}\n";
    return 1;
}
