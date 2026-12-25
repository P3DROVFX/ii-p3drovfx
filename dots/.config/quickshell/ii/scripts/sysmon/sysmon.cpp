// sysmon — the System Monitor app's backend.
//
//   sysmon live   [--state DIR] [--interval MS]   NDJSON on stdout, commands on stdin
//   sysmon record [--state DIR]                   one line of history a minute, and the charge and
//                                                 use of Bluetooth accessories as they change
//   sysmon once   [--state DIR]                   machine + one tick, then exits (tests, debugging)
//
// Everything is read straight from /proc, /sys, the udev database, netlink and NVML (dlopen'd,
// never linked), so a tick costs a few milliseconds and spawns nothing. What is slow or may block
// (UDisks2, statvfs, iw, ping, NVML, BlueZ) lives in worker threads.
//
// Messages: `machine` (what the computer has; again on every hotplug), `tick` (every interval),
// `history`, `accessories`, `rows` and `detail` (answers) and `result` (what an action did). Raw units everywhere: bytes,
// bytes/s, percent of the whole machine, °C, W, MHz, seconds. null = the kernel does not say.
//
// Commands, one per line:
//   interval MS | pause | resume | want procs,tree,net,ping | expand PID,PID | detail PID
//   history 1h|24h | accessories | signal NAME PID:START[,…] | nice N PID:START[,…] | eject DISK | rescan | quit
//
// SYSMON_ROOT prefixes every /proc and /sys path, so the tests can describe any computer.

#include <arpa/inet.h>
#include <cctype>
#include <cerrno>
#include <climits>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <gio/gio.h>
#include <ifaddrs.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/sock_diag.h>
#include <linux/tcp.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/ip_icmp.h>
#include <poll.h>
#include <pwd.h>
#include <sys/file.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using std::string;
using std::string_view;
using std::vector;
using u64 = uint64_t;
using i64 = int64_t;

// ── Small tools ─────────────────────────────────────────────────────────────

static string ROOT;
static string P(const string &path) { return ROOT + path; }

static double monotonic() {
    timespec t{};
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static bool slurp(int dir, const char *path, string &out) {
    out.clear();
    int fd = openat(dir, path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    char buf[8192];
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0) {
        out.append(buf, n);
        if (n < (ssize_t)sizeof buf && out.size() < 4096) break;
    }
    close(fd);
    return n >= 0;
}
static string slurp(const string &path) {
    string s;
    slurp(AT_FDCWD, path.c_str(), s);
    return s;
}
static string trim(string s) {
    while (!s.empty() && isspace((unsigned char)s.back())) s.pop_back();
    size_t i = 0;
    while (i < s.size() && isspace((unsigned char)s[i])) i++;
    return s.substr(i);
}
static string line(const string &path) { return trim(slurp(path)); }
static bool exists(const string &path) { return access(path.c_str(), F_OK) == 0; }

using Num = std::optional<double>;
static Num number(const string &path) {
    string s = line(path);
    if (s.empty()) return {};
    char *end = nullptr;
    double v = strtod(s.c_str(), &end);
    return end == s.c_str() ? Num{} : Num{v};
}
static string linkBase(const string &path) {
    char b[PATH_MAX];
    ssize_t n = readlink(path.c_str(), b, sizeof b - 1);
    if (n <= 0) return "";
    string s(b, n);
    return s.substr(s.rfind('/') + 1);
}
static string realPath(const string &path) {
    char b[PATH_MAX];
    return realpath(path.c_str(), b) ? string(b) : string();
}
static vector<string> list(const string &dir) {
    vector<string> out;
    if (DIR *d = opendir(dir.c_str())) {
        while (dirent *e = readdir(d))
            if (e->d_name[0] != '.') out.push_back(e->d_name);
        closedir(d);
    }
    std::sort(out.begin(), out.end(), [](const string &a, const string &b) { return strverscmp(a.c_str(), b.c_str()) < 0; });
    return out;
}
static vector<string> split(const string &s, char sep) {
    vector<string> out;
    size_t i = 0;
    while (i <= s.size()) {
        size_t j = s.find(sep, i);
        if (j == string::npos) j = s.size();
        if (j > i) out.push_back(s.substr(i, j - i));
        i = j + 1;
    }
    return out;
}
static bool startsWith(string_view s, string_view p) { return s.substr(0, p.size()) == p; }
static bool endsWith(string_view s, string_view p) { return s.size() >= p.size() && s.substr(s.size() - p.size()) == p; }

// "0-3,8" → 0 1 2 3 8
static vector<int> cpuList(const string &s) {
    vector<int> out;
    for (auto &part : split(s, ',')) {
        int a = 0, b = 0;
        int n = sscanf(part.c_str(), "%d-%d", &a, &b);
        if (n == 1) b = a;
        if (n >= 1)
            for (int i = a; i <= b; i++) out.push_back(i);
    }
    return out;
}

static string capture(const vector<string> &argv, int timeoutMs = 4000) {
    int p[2];
    if (pipe2(p, O_CLOEXEC)) return "";
    vector<char *> av;
    for (auto &a : argv) av.push_back(const_cast<char *>(a.c_str()));
    av.push_back(nullptr);
    pid_t pid = fork();
    if (pid == 0) {
        prctl(PR_SET_PDEATHSIG, SIGKILL);
        int nul = open("/dev/null", O_RDWR);
        dup2(nul, 0);
        dup2(p[1], 1);
        dup2(nul, 2);
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, nullptr);
        setenv("LC_ALL", "C", 1);
        execvp(av[0], av.data());
        _exit(127);
    }
    close(p[1]);
    string out;
    if (pid > 0) {
        double end = monotonic() + timeoutMs / 1000.0;
        char buf[4096];
        while (true) {
            int left = (int)((end - monotonic()) * 1000);
            pollfd f{p[0], POLLIN, 0};
            if (left <= 0 || poll(&f, 1, left) <= 0) {
                kill(pid, SIGKILL);
                break;
            }
            ssize_t n = read(p[0], buf, sizeof buf);
            if (n <= 0) break;
            out.append(buf, n);
        }
        waitpid(pid, nullptr, 0);
    }
    close(p[0]);
    return out;
}

// ── JSON out ────────────────────────────────────────────────────────────────

struct Json {
    string s;
    bool comma = false;
    void sep() {
        if (comma) s += ',';
        comma = true;
    }
    Json &open(char c) {
        sep();
        s += c;
        comma = false;
        return *this;
    }
    Json &close(char c) {
        s += c;
        comma = true;
        return *this;
    }
    Json &key(string_view k) {
        str(k);
        s += ':';
        comma = false;
        return *this;
    }
    Json &str(string_view v) {
        sep();
        s += '"';
        for (size_t i = 0; i < v.size();) {
            unsigned char c = v[i];
            if (c == '"' || c == '\\') {
                s += '\\';
                s += c;
                i++;
            } else if (c < 0x20) {
                char b[8];
                snprintf(b, sizeof b, "\\u%04x", c);
                s += b;
                i++;
            } else if (c < 0x80) {
                s += c;
                i++;
            } else { // a process may call itself anything: only whole UTF-8 sequences go through
                int n = c >= 0xf0 && c < 0xf5 ? 4 : c >= 0xe0 ? (c < 0xf0 ? 3 : 0) : c >= 0xc2 ? 2 : 0;
                bool ok = n && i + n <= v.size();
                for (int k = 1; ok && k < n; k++) ok = ((unsigned char)v[i + k] & 0xc0) == 0x80;
                if (ok && n == 3 && c == 0xed && (unsigned char)v[i + 1] >= 0xa0) ok = false;
                if (ok) {
                    s.append(v.substr(i, n));
                    i += n;
                } else {
                    s += '?';
                    i++;
                }
            }
        }
        s += '"';
        return *this;
    }
    Json &num(double v, int digits = 1) {
        if (!std::isfinite(v)) return null();
        sep();
        char b[40];
        int n = snprintf(b, sizeof b, "%.*f", digits, v);
        if (digits > 0) {
            while (n > 0 && b[n - 1] == '0') n--;
            if (n > 0 && b[n - 1] == '.') n--;
        }
        string_view t(b, n);
        s += t == "-0" ? "0" : t;
        return *this;
    }
    Json &num(const Num &v, int digits = 1) { return v ? num(*v, digits) : null(); }
    Json &boolean(bool v) {
        sep();
        s += v ? "true" : "false";
        return *this;
    }
    Json &null() {
        sep();
        s += "null";
        return *this;
    }
    // key + value
    Json &kv(string_view k, string_view v) { return key(k).str(v); }
    Json &kn(string_view k, double v, int d = 1) { return key(k).num(v, d); }
    Json &kn(string_view k, const Num &v, int d = 1) { return key(k).num(v, d); }
    Json &kb(string_view k, bool v) { return key(k).boolean(v); }
};

static std::mutex outLock;
static void emit(Json &j) {
    j.s += '\n';
    std::lock_guard<std::mutex> g(outLock);
    size_t done = 0;
    while (done < j.s.size()) {
        ssize_t n = write(1, j.s.data() + done, j.s.size() - done);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) _exit(0); // the app is gone
        done += n;
    }
}

// ── Udev database and hwmon ─────────────────────────────────────────────────

static std::map<string, string> udevProps(const string &id) {
    std::map<string, string> out;
    for (auto &l : split(slurp(P("/run/udev/data/" + id)), '\n'))
        if (startsWith(l, "E:")) {
            size_t e = l.find('=');
            if (e != string::npos) out[l.substr(2, e - 2)] = l.substr(e + 1);
        }
    return out;
}

struct Hwmon {
    string path, name;
};
static vector<Hwmon> hwmons() {
    vector<Hwmon> out;
    for (auto &h : list(P("/sys/class/hwmon"))) {
        string p = P("/sys/class/hwmon/" + h);
        out.push_back({p, line(p + "/name")});
    }
    return out;
}
static string hwmonUnder(const string &device) {
    for (string sub : {"/hwmon", ""})
        for (auto &h : list(device + sub))
            if (startsWith(h, "hwmon") && exists(device + sub + "/" + h + "/name")) return device + sub + "/" + h;
    return "";
}
static Num milli(const string &path) {
    Num v = number(path);
    if (v) *v /= 1000;
    return v;
}

// ── Processor ───────────────────────────────────────────────────────────────

struct CpuGroup {
    string kind; // performance | efficiency | lowpower | compact
    vector<int> cpus;
};
struct Socket {
    int id = 0;
    string model;
    int cores = 0;
    vector<int> cpus;
    vector<CpuGroup> groups;
    Num maxMhz;
    string tempPath;
    double usage = 0;
    Num temp, mhz;
};

struct Cpu {
    vector<Socket> sockets;
    vector<int> socketOf;
    vector<double> thread; // percent, by cpu number
    vector<std::array<u64, 2>> prev;
    std::array<u64, 2> prevAll{};
    double usage = 0;
    bool sampled = false;

    static string cpuDir(int c) { return P("/sys/devices/system/cpu/cpu" + std::to_string(c)); }

    void discover() {
        sockets.clear();
        std::map<int, Socket> by;
        std::map<int, std::set<int>> cores;
        vector<int> online = cpuList(line(P("/sys/devices/system/cpu/online")));
        string info = slurp(P("/proc/cpuinfo")), model;
        for (auto &l : split(info, '\n'))
            if (startsWith(l, "model name") || startsWith(l, "Model") || startsWith(l, "Hardware")) {
                size_t c = l.find(':');
                if (c != string::npos) model = trim(l.substr(c + 1));
                if (startsWith(l, "model name")) break;
            }
        std::set<int> atom;
        for (int c : cpuList(line(P("/sys/devices/cpu_atom/cpus")))) atom.insert(c);
        for (int c : cpuList(line(P("/sys/devices/cpu_lowpower/cpus")))) atom.insert(c);
        int top = 0;
        for (int c : online) top = std::max(top, c);
        socketOf.assign(top + 1, 0);
        std::map<int, std::map<int, vector<int>>> kinds; // socket → rank → cpus
        std::map<int, std::map<long, vector<int>>> speeds;
        bool amd = info.find("AuthenticAMD") != string::npos;
        for (int c : online) {
            string d = cpuDir(c);
            int pkg = (int)number(d + "/topology/physical_package_id").value_or(0);
            if (pkg < 0) pkg = 0;
            Socket &s = by[pkg];
            s.id = pkg;
            s.model = model;
            s.cpus.push_back(c);
            socketOf[c] = pkg;
            string siblings = line(d + "/topology/thread_siblings_list");
            auto sib = cpuList(siblings);
            cores[pkg].insert(sib.empty() ? c : sib[0]);
            Num mx = number(d + "/cpufreq/cpuinfo_max_freq");
            if (mx) {
                s.maxMhz = std::max(s.maxMhz.value_or(0), *mx / 1000);
                speeds[pkg][(long)*mx].push_back(c);
            }
            // The low-power island of an Intel chip has no L3 of its own to show.
            int rank = !atom.count(c) ? 0 : exists(d + "/cache/index3") ? 1 : 2;
            kinds[pkg][rank].push_back(c);
        }
        for (auto &[pkg, s] : by) {
            s.cores = (int)cores[pkg].size();
            if (!atom.empty() && kinds[pkg].size() > 1) {
                static const char *names[] = {"performance", "efficiency", "lowpower"};
                for (auto &[r, cp] : kinds[pkg]) s.groups.push_back({names[r], cp});
            } else if (amd && speeds[pkg].size() > 1) {
                // Preferred cores differ by a few percent; the compact ones by far more.
                long best = speeds[pkg].rbegin()->first;
                CpuGroup full{"performance", {}}, compact{"compact", {}};
                for (auto &[hz, cp] : speeds[pkg])
                    for (int c : cp) (hz * 100 < best * 85 ? compact : full).cpus.push_back(c);
                if (!compact.cpus.empty()) {
                    std::sort(full.cpus.begin(), full.cpus.end());
                    std::sort(compact.cpus.begin(), compact.cpus.end());
                    s.groups = {full, compact};
                }
            }
            sockets.push_back(s);
        }
        findTemps();
        thread.assign(top + 1, 0);
        prev.assign(top + 1, {});
        sampled = false;
        prevAll = {};
    }

    void findTemps() {
        size_t k10 = 0;
        for (auto &h : hwmons()) {
            if (h.name == "coretemp") {
                for (int i = 1; i < 8; i++) {
                    int id = -1;
                    string l = line(h.path + "/temp" + std::to_string(i) + "_label");
                    if (sscanf(l.c_str(), "Package id %d", &id) == 1)
                        for (auto &s : sockets)
                            if (s.id == id) s.tempPath = h.path + "/temp" + std::to_string(i) + "_input";
                }
            } else if ((h.name == "k10temp" || h.name == "zenpower") && k10 < sockets.size()) {
                sockets[k10++].tempPath = h.path + "/temp1_input";
            } else if (sockets.size() == 1 && sockets[0].tempPath.empty() && (h.name == "cpu_thermal" || h.name == "cpu"))
                sockets[0].tempPath = h.path + "/temp1_input";
        }
        if (sockets.size() == 1 && sockets[0].tempPath.empty())
            for (auto &z : list(P("/sys/class/thermal"))) {
                string d = P("/sys/class/thermal/" + z);
                if (line(d + "/type") == "x86_pkg_temp") sockets[0].tempPath = d + "/temp";
            }
    }

    static std::array<u64, 2> parse(const char *p) { // busy, total
        u64 v[8] = {};
        sscanf(p, "%lu %lu %lu %lu %lu %lu %lu %lu", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7]);
        u64 total = 0;
        for (u64 x : v) total += x;
        return {total - v[3] - v[4], total};
    }
    static double pct(const std::array<u64, 2> &a, const std::array<u64, 2> &b) {
        if (b[1] <= a[1] || b[0] < a[0]) return 0;
        return std::min(100.0, 100.0 * (b[0] - a[0]) / (b[1] - a[1]));
    }

    void sample(bool sensors) {
        string s = slurp(P("/proc/stat"));
        bool had = prevAll[1] > 0;
        std::map<int, std::pair<double, int>> sum;
        for (auto &l : split(s, '\n')) {
            if (!startsWith(l, "cpu")) break;
            if (l[3] == ' ') {
                auto v = parse(l.c_str() + 4);
                usage = pct(prevAll, v);
                prevAll = v;
                continue;
            }
            char *end;
            int c = (int)strtol(l.c_str() + 3, &end, 10);
            if (c < 0 || c >= (int)prev.size()) continue;
            auto v = parse(end + 1);
            thread[c] = had ? pct(prev[c], v) : 0;
            prev[c] = v;
            sum[socketOf[c]].first += thread[c];
            sum[socketOf[c]].second++;
        }
        for (auto &k : sockets) {
            k.usage = sum[k.id].second ? sum[k.id].first / sum[k.id].second : 0;
            if (!sensors) continue;
            k.temp = k.tempPath.empty() ? Num{} : milli(k.tempPath);
            // Asking a core for its speed may interrupt it: a handful is enough for an average.
            size_t step = std::max<size_t>(1, k.cpus.size() / 16);
            double hz = 0;
            int n = 0;
            for (size_t i = 0; i < k.cpus.size(); i += step)
                if (Num f = number(cpuDir(k.cpus[i]) + "/cpufreq/scaling_cur_freq")) hz += *f, n++;
            k.mhz = n ? Num{hz / n / 1000} : Num{};
        }
        if (!had) usage = 0;
        sampled = had;
    }
};

// ── Memory ──────────────────────────────────────────────────────────────────

struct Memory {
    double total = 0, used = 0, cache = 0, available = 0, swapTotal = 0, swapUsed = 0;
    struct Module {
        double size;
        string form, type, locator, bank, maker, part;
        int mts;
    };
    vector<Module> modules;
    int slots = 0;

    void discover() {
        modules.clear();
        auto e = udevProps("+dmi:id");
        slots = atoi(e["MEMORY_ARRAY_NUM_DEVICES"].c_str());
        for (int i = 0; i < std::max(slots, 1); i++) {
            string k = "MEMORY_DEVICE_" + std::to_string(i) + "_";
            double size = strtod(e[k + "SIZE"].c_str(), nullptr);
            if (size <= 0) continue;
            int mts = atoi(e[k + "CONFIGURED_SPEED_MTS"].c_str());
            if (!mts) mts = atoi(e[k + "SPEED_MTS"].c_str());
            modules.push_back({size, e[k + "FORM_FACTOR"], e[k + "TYPE"], e[k + "LOCATOR"], e[k + "BANK_LOCATOR"],
                               e[k + "MANUFACTURER"], e[k + "PART_NUMBER"], mts});
        }
    }
    void sample() {
        std::map<string, double> m;
        for (auto &l : split(slurp(P("/proc/meminfo")), '\n')) {
            size_t c = l.find(':');
            if (c != string::npos) m[l.substr(0, c)] = strtod(l.c_str() + c + 1, nullptr) * 1024;
        }
        total = m["MemTotal"];
        available = m["MemAvailable"];
        used = total - available;
        // Only what is given back on demand, so used + cache + free is the whole.
        cache = std::clamp(m["Buffers"] + m["Cached"] + m["SReclaimable"] - m["Shmem"], 0.0, std::max(0.0, available - m["MemFree"]));
        swapTotal = m["SwapTotal"];
        swapUsed = swapTotal - m["SwapFree"];
    }
};

// ── Graphics and NPU ────────────────────────────────────────────────────────

// Just what is used of NVML: the header is not part of the driver package.
struct Nvml {
    using Dev = void *;
    struct Util { unsigned gpu, memory; };
    struct Mem { unsigned long long total, free, used; };
    struct ProcUtil { unsigned pid; unsigned long long ts; unsigned sm, mem, enc, dec; };
    struct ProcInfo { unsigned pid; unsigned long long mem; unsigned gi, ci; };
    void *lib = nullptr;
    bool up = false;
    int (*init)() = nullptr, (*shutdown)() = nullptr;
    int (*byBus)(const char *, Dev *) = nullptr;
    int (*util)(Dev, Util *) = nullptr;
    int (*memory)(Dev, Mem *) = nullptr;
    int (*temp)(Dev, int, unsigned *) = nullptr;
    int (*power)(Dev, unsigned *) = nullptr;
    int (*clock)(Dev, int, unsigned *) = nullptr;
    int (*fan)(Dev, unsigned *) = nullptr;
    int (*enc)(Dev, unsigned *, unsigned *) = nullptr;
    int (*dec)(Dev, unsigned *, unsigned *) = nullptr;
    int (*procUtil)(Dev, ProcUtil *, unsigned *, unsigned long long) = nullptr;
    int (*gfxProcs)(Dev, unsigned *, ProcInfo *) = nullptr;
    int (*cmpProcs)(Dev, unsigned *, ProcInfo *) = nullptr;

    bool start() {
        if (up) return true;
        if (!lib) {
            lib = dlopen("libnvidia-ml.so.1", RTLD_LAZY | RTLD_LOCAL);
            if (!lib) return false;
            auto get = [&](auto &f, const char *n) { f = reinterpret_cast<std::decay_t<decltype(f)>>(dlsym(lib, n)); };
            get(init, "nvmlInit_v2");
            get(shutdown, "nvmlShutdown");
            get(byBus, "nvmlDeviceGetHandleByPciBusId_v2");
            get(util, "nvmlDeviceGetUtilizationRates");
            get(memory, "nvmlDeviceGetMemoryInfo");
            get(temp, "nvmlDeviceGetTemperature");
            get(power, "nvmlDeviceGetPowerUsage");
            get(clock, "nvmlDeviceGetClockInfo");
            get(fan, "nvmlDeviceGetFanSpeed");
            get(enc, "nvmlDeviceGetEncoderUtilization");
            get(dec, "nvmlDeviceGetDecoderUtilization");
            get(procUtil, "nvmlDeviceGetProcessUtilization");
            get(gfxProcs, "nvmlDeviceGetGraphicsRunningProcesses_v3");
            get(cmpProcs, "nvmlDeviceGetComputeRunningProcesses_v3");
        }
        up = init && byBus && init() == 0;
        return up;
    }
    void stop(bool unload) {
        if (up && shutdown) shutdown();
        up = false;
        if (unload && lib) {
            dlclose(lib);
            lib = nullptr;
        }
    }
};

struct GpuRead {
    Num usage, temp, power, mhz, fanRpm, fanPct, vramUsed, vramTotal, enc, dec, video;
    std::unordered_map<int, float> perPid;
    std::unordered_map<int, double> memPid;
};
struct Gpu {
    string id, name, driver, vendor, pci, dev, hwmon;
    bool integrated = false;
    Num maxMhz;
    string state; // ok | sleep | noread
    GpuRead r;
    int linkGen = 0, linkWidth = 0;
    Num activeMs, suspendedMs;
};
struct Npu {
    string id, name, driver, dev, state;
    Num usage, mhz, maxMhz, memory, activeMs, suspendedMs;
    u64 prevBusy = 0;
    double prevAt = 0;
};

static string pciName(const string &pci) {
    auto e = udevProps("+pci:" + pci);
    string n = e["ID_MODEL_FROM_DATABASE"];
    // "GA107BM [GeForce RTX 3050]": the name people know is the one in brackets.
    size_t a = n.find('['), b = n.rfind(']');
    if (a != string::npos && b != string::npos && b > a) n = n.substr(a + 1, b - a - 1);
    return n;
}
static int pcieGen(const string &speed) {
    double g = strtod(speed.c_str(), nullptr);
    return g >= 64 ? 6 : g >= 32 ? 5 : g >= 16 ? 4 : g >= 8 ? 3 : g >= 5 ? 2 : g > 0 ? 1 : 0;
}
static bool asleep(const string &dev) {
    string s = line(dev + "/power/runtime_status");
    return s == "suspended" || s == "suspending";
}

// Engine time per DRM client, out of /proc/PID/fdinfo.
struct DrmClient {
    double render = 0, video = 0, enc = 0, dec = 0, npu = 0; // ns, or cycles over `total`
    double total = 0;                                       // xe counts cycles: this is its clock
    double memory = 0;
    double at = 0;
};

struct Graphics {
    vector<Gpu> gpus;
    vector<Npu> npus;
    // NVML answers in a thread of its own: waking a card or asking a busy one can take long.
    std::mutex lock;
    std::condition_variable wake;
    std::thread worker;
    std::map<string, GpuRead> nv;    // by pci, last answer
    std::map<string, bool> nvBroken; // the driver is there, NVML is not
    bool quit = false, kick = false, threaded = false;

    ~Graphics() { stop(); }
    void stop() {
        {
            std::lock_guard<std::mutex> g(lock);
            quit = true;
        }
        wake.notify_all();
        if (worker.joinable()) worker.join();
    }

    void discover() {
        gpus.clear();
        npus.clear();
        for (auto &c : list(P("/sys/class/drm"))) {
            if (!startsWith(c, "card") || c.find('-') != string::npos) continue;
            Gpu g;
            g.id = c;
            g.dev = P("/sys/class/drm/" + c + "/device");
            g.driver = linkBase(g.dev + "/driver");
            // A virtual machine's screen is not a graphics card.
            static const std::set<string> fake{"virtio-pci", "virtio_gpu", "qxl", "bochs-drm", "vmwgfx", "vboxvideo", "simple-framebuffer", "cirrus", "cirrus-qemu", "hyperv_drm", "ast", "mgag200", "evdi", "vkms", "faux_driver"};
            if (g.driver.empty() || fake.count(g.driver)) continue;
            string target = realPath(g.dev);
            g.pci = target.substr(target.rfind('/') + 1);
            string v = line(g.dev + "/vendor");
            g.vendor = v == "0x8086" ? "intel" : v == "0x1002" ? "amd" : v == "0x10de" ? "nvidia" : "";
            g.hwmon = hwmonUnder(g.dev);
            g.name = pciName(g.pci);
            if (g.vendor == "nvidia")
                for (auto &l : split(slurp(P("/proc/driver/nvidia/gpus/" + g.pci + "/information")), '\n'))
                    if (startsWith(l, "Model:")) g.name = trim(l.substr(6));
            if (g.vendor == "intel") g.integrated = startsWith(g.pci, "0000:00:");
            // An APU's graphics has no power limit of its own to set.
            if (g.vendor == "amd") g.integrated = !g.hwmon.empty() && !exists(g.hwmon + "/power1_cap");
            for (const char *f : {"/gt_RP0_freq_mhz", "/device/tile0/gt0/freq0/rp0_freq"})
                if (!g.maxMhz) g.maxMhz = number(P("/sys/class/drm/" + c + f));
            if (!g.integrated) {
                g.linkGen = pcieGen(line(g.dev + "/max_link_speed"));
                g.linkWidth = (int)number(g.dev + "/max_link_width").value_or(0);
                if (g.linkWidth > 32) g.linkWidth = 0;
            }
            gpus.push_back(g);
        }
        // The card that does the work first: the discrete ones, then the one in the processor.
        std::stable_sort(gpus.begin(), gpus.end(), [](const Gpu &a, const Gpu &b) { return a.integrated < b.integrated; });
        for (auto &a : list(P("/sys/class/accel"))) {
            Npu n;
            n.id = a;
            n.dev = P("/sys/class/accel/" + a + "/device");
            n.driver = linkBase(n.dev + "/driver");
            string target = realPath(n.dev);
            n.name = pciName(target.substr(target.rfind('/') + 1));
            n.maxMhz = number(n.dev + "/npu_max_frequency_mhz");
            npus.push_back(n);
        }
    }

    void nvRead(Nvml &nvml, const string &pci, std::map<string, unsigned long long> &seen, bool procs) {
        GpuRead r;
        Nvml::Dev d = nullptr;
        if (nvml.byBus(pci.c_str(), &d) != 0) return;
        Nvml::Util u{};
        if (nvml.util && nvml.util(d, &u) == 0) r.usage = u.gpu;
        Nvml::Mem m{};
        if (nvml.memory && nvml.memory(d, &m) == 0) r.vramUsed = (double)m.used, r.vramTotal = (double)m.total;
        unsigned x = 0, y = 0;
        if (nvml.temp && nvml.temp(d, 0, &x) == 0) r.temp = x;
        if (nvml.power && nvml.power(d, &x) == 0) r.power = x / 1000.0;
        if (nvml.clock && nvml.clock(d, 0, &x) == 0) r.mhz = x;
        if (nvml.fan && nvml.fan(d, &x) == 0) r.fanPct = x;
        if (nvml.enc && nvml.enc(d, &x, &y) == 0) r.enc = x;
        if (nvml.dec && nvml.dec(d, &x, &y) == 0) r.dec = x;
        if (procs) {
            for (auto f : {nvml.gfxProcs, nvml.cmpProcs}) {
                if (!f) continue;
                Nvml::ProcInfo info[128];
                unsigned n = 128;
                if (f(d, &n, info) != 0) continue;
                for (unsigned i = 0; i < n; i++) {
                    r.perPid.emplace(info[i].pid, 0.f);
                    if (info[i].mem != ~0ull) r.memPid[info[i].pid] = (double)info[i].mem;
                }
            }
            if (nvml.procUtil) {
                Nvml::ProcUtil s[256];
                unsigned n = 256;
                unsigned long long last = seen[pci];
                std::unordered_map<int, float> sum;
                std::unordered_map<int, int> count;
                if (nvml.procUtil(d, s, &n, last) == 0)
                    for (unsigned i = 0; i < n && i < 256; i++) {
                        if (s[i].ts <= last) continue;
                        seen[pci] = std::max(seen[pci], s[i].ts);
                        if (s[i].sm <= 100) sum[s[i].pid] += s[i].sm, count[s[i].pid]++;
                    }
                for (auto &[pid, x] : sum) r.perPid[pid] = x / count[pid];
            }
        }
        std::lock_guard<std::mutex> g(lock);
        nv[pci] = std::move(r);
    }

    // One round in the caller's thread, and the library closed again: for the recorder.
    void nvOnce() {
        Nvml nvml;
        std::map<string, unsigned long long> seen;
        for (auto &g : gpus)
            if (g.driver == "nvidia" && !asleep(g.dev) && nvml.start()) nvRead(nvml, g.pci, seen, false);
        nvml.stop(true);
    }

    void nvLoop() {
        Nvml nvml;
        std::map<string, unsigned long long> seen;
        std::map<string, int> idle;
        std::map<string, double> restUntil;
        while (true) {
            vector<std::array<string, 2>> cards;
            {
                std::unique_lock<std::mutex> g(lock);
                wake.wait(g, [&] { return quit || kick; });
                if (quit) break;
                kick = false;
                for (auto &c : gpus)
                    if (c.driver == "nvidia") cards.push_back({c.pci, c.dev});
            }
            bool any = false;
            for (auto &[pci, dev] : cards) {
                // An open NVML session keeps the card from sleeping. When nobody uses it, let go
                // for a while and look at runtime_status, which wakes nothing.
                if (asleep(dev)) {
                    idle[pci] = 0;
                    restUntil[pci] = 0;
                    std::lock_guard<std::mutex> g(lock);
                    nv.erase(pci);
                    continue;
                }
                if (monotonic() < restUntil[pci]) continue;
                bool ok = nvml.start();
                {
                    std::lock_guard<std::mutex> g(lock);
                    nvBroken[pci] = !ok;
                }
                if (!ok) continue;
                nvRead(nvml, pci, seen, true);
                std::lock_guard<std::mutex> g(lock);
                auto &r = nv[pci];
                bool canSleep = line(dev + "/power/control") == "auto";
                idle[pci] = canSleep && r.usage.value_or(0) < 1 && r.perPid.empty() ? idle[pci] + 1 : 0;
                if (idle[pci] >= 10) {
                    idle[pci] = 0;
                    restUntil[pci] = monotonic() + 20;
                } else
                    any = true;
            }
            if (!any && nvml.up) nvml.stop(false);
        }
        nvml.stop(false);
    }

    void pump() {
        bool need = false;
        for (auto &g : gpus) need |= g.driver == "nvidia";
        if (!need || !ROOT.empty()) return;
        if (!threaded) {
            threaded = true;
            worker = std::thread([this] { nvLoop(); });
        }
        {
            std::lock_guard<std::mutex> g(lock);
            kick = true;
        }
        wake.notify_all();
    }

    // `clients`: usage per card out of fdinfo (by pci), already as percent.
    void sample(const std::map<string, GpuRead> &clients) {
        for (auto &g : gpus) {
            g.activeMs = number(g.dev + "/power/runtime_active_time");
            g.suspendedMs = number(g.dev + "/power/runtime_suspended_time");
            if (asleep(g.dev)) {
                g.state = "sleep";
                g.r = {};
                continue;
            }
            auto it = clients.find(g.pci);
            GpuRead r = it != clients.end() ? it->second : GpuRead{};
            if (g.driver == "nvidia") {
                std::lock_guard<std::mutex> l(lock);
                auto n = nv.find(g.pci);
                r = n != nv.end() ? n->second : GpuRead{};
                g.state = nvBroken[g.pci] ? "noread" : r.usage ? "ok" : "reading";
            } else if (g.driver == "amdgpu") {
                if (Num v = number(g.dev + "/gpu_busy_percent")) r.usage = v;
                r.vramUsed = number(g.dev + "/mem_info_vram_used");
                r.vramTotal = number(g.dev + "/mem_info_vram_total");
                r.temp = milli(g.hwmon + "/temp1_input");
                for (const char *f : {"/power1_average", "/power1_input"})
                    if (!r.power)
                        if (Num v = number(g.hwmon + f)) r.power = *v / 1e6;
                if (Num v = number(g.hwmon + "/freq1_input")) r.mhz = *v / 1e6;
                r.fanRpm = number(g.hwmon + "/fan1_input");
                g.state = r.usage ? "ok" : "noread";
            } else {
                if (!g.hwmon.empty()) {
                    r.temp = milli(g.hwmon + "/temp1_input");
                    r.fanRpm = number(g.hwmon + "/fan1_input");
                }
                string base = P("/sys/class/drm/" + g.id);
                for (const char *f : {"/gt_act_freq_mhz", "/device/tile0/gt0/freq0/act_freq"})
                    if (!r.mhz) r.mhz = number(base + f);
                bool counts = g.driver == "i915" || g.driver == "xe" || g.driver == "msm" || g.driver == "panfrost" || g.driver == "panthor" || g.driver == "v3d";
                if (counts && !r.usage) r.usage = 0;
                g.state = counts ? "ok" : "noread";
            }
            g.r = std::move(r);
        }
        double now = monotonic();
        for (auto &n : npus) {
            n.activeMs = number(n.dev + "/power/runtime_active_time");
            n.suspendedMs = number(n.dev + "/power/runtime_suspended_time");
            n.usage = {};
            Num busy = number(n.dev + "/npu_busy_time_us");
            if (busy) {
                n.state = "ok";
                if (n.prevAt > 0 && now > n.prevAt && *busy >= n.prevBusy)
                    n.usage = std::min(100.0, (*busy - n.prevBusy) / ((now - n.prevAt) * 1e6) * 100);
                n.prevBusy = (u64)*busy;
                n.prevAt = now;
                n.mhz = number(n.dev + "/npu_current_frequency_mhz");
                n.memory = number(n.dev + "/npu_memory_utilization");
            } else {
                auto it = clients.find("npu:" + n.id);
                n.usage = it != clients.end() ? it->second.usage : Num{};
                if (it != clients.end()) n.memory = it->second.vramUsed;
                n.state = n.usage ? "ok" : "noread";
            }
        }
    }
};

// ── Disks ───────────────────────────────────────────────────────────────────

struct Volume {
    string mount, label, fs;
    double total = 0, free = 0;
};
struct Smart {
    bool known = false, failing = false, ejectable = false;
    Num badSectors, life, hours, temp;
};
struct Disk {
    string id, model, kind; // nvme | ssd | hdd | usb | sd | virtual
    double size = 0;
    bool usb = false, removable = false, rotational = false;
    int rpm = 0;
    string tempPath;
    vector<Volume> volumes;
    Smart smart;
    double read = 0, write = 0, busy = 0;
    Num latency, temp;
    double nextTemp = 0;
    double totalRead = 0, totalWrite = 0; // since boot
    std::array<u64, 5> prev{};            // ios, sectors read, sectors written, ms, busy ms
    double at = 0;
};

// Partition, LUKS, LVM or RAID → the disks under it.
static void disksUnder(const string &kname, std::set<string> &out, int depth = 0) {
    if (depth > 6) return;
    string d = P("/sys/class/block/" + kname);
    auto slaves = list(d + "/slaves");
    if (!slaves.empty()) {
        for (auto &s : slaves) disksUnder(s, out, depth + 1);
        return;
    }
    if (exists(d + "/partition")) {
        string r = realPath(d);
        r = r.substr(0, r.rfind('/'));
        disksUnder(r.substr(r.rfind('/') + 1), out, depth + 1);
    } else if (exists(d))
        out.insert(kname);
}
static string unescapeMount(const string &s) {
    string o;
    for (size_t i = 0; i < s.size(); i++)
        if (s[i] == '\\' && i + 3 < s.size() && isdigit((unsigned char)s[i + 1])) {
            o += (char)strtol(s.substr(i + 1, 3).c_str(), nullptr, 8);
            i += 3;
        } else
            o += s[i];
    return o;
}

struct Mount {
    string target, source, fs, kname;
};
static vector<Mount> mounts() {
    vector<Mount> out;
    std::set<string> seen;
    for (auto &l : split(slurp(P("/proc/self/mountinfo")), '\n')) {
        size_t dash = l.find(" - ");
        if (dash == string::npos) continue;
        auto a = split(l.substr(0, dash), ' ');
        auto b = split(l.substr(dash + 3), ' ');
        if (a.size() < 5 || b.size() < 2 || !startsWith(b[1], "/dev/")) continue;
        if (b[0] == "squashfs" || b[0] == "erofs" || b[0] == "iso9660") continue;
        Mount m{unescapeMount(a[4]), b[1], b[0], ""};
        if (m.target == "/boot" || startsWith(m.target, "/boot/") || m.target == "/efi" || startsWith(m.target, "/var/lib/docker/") || startsWith(m.target, "/run/credentials")) continue;
        string real = ROOT.empty() ? realPath(m.source) : m.source;
        m.kname = real.substr(real.rfind('/') + 1);
        if (startsWith(m.kname, "loop")) continue;
        // Subvolumes and bind mounts of one file system share its space: the shortest path speaks for it.
        bool dup = false;
        for (auto &o : out)
            if (o.kname == m.kname) {
                dup = true;
                if (m.target.size() < o.target.size()) o = m;
            }
        if (!dup) out.push_back(m);
    }
    return out;
}

struct Disks {
    vector<Disk> disks;

    void discover() {
        std::map<string, Disk> old;
        for (auto &d : disks) old[d.id] = d;
        disks.clear();
        for (auto &b : list(P("/sys/block"))) {
            string d = P("/sys/block/" + b);
            if (startsWith(b, "loop") || startsWith(b, "zram") || startsWith(b, "ram") || startsWith(b, "dm-") || startsWith(b, "md") || startsWith(b, "sr") || startsWith(b, "fd") || startsWith(b, "nbd") || startsWith(b, "zd")) continue;
            if (b.find("boot") != string::npos || b.find("rpmb") != string::npos) continue;
            double size = number(d + "/size").value_or(0) * 512;
            if (size <= 0) continue; // a card reader with no card
            Disk k;
            if (old.count(b)) k = old[b];
            k.id = b;
            k.size = size;
            string real = realPath(d);
            k.usb = real.find("/usb") != string::npos;
            k.removable = k.usb || number(d + "/removable").value_or(0) == 1;
            k.rotational = number(d + "/queue/rotational").value_or(0) == 1;
            k.model = line(d + "/device/model");
            auto e = udevProps("b" + line(d + "/dev"));
            if (k.model.empty()) k.model = e["ID_MODEL"].empty() ? line(d + "/device/name") : e["ID_MODEL"];
            std::replace(k.model.begin(), k.model.end(), '_', ' ');
            k.rpm = atoi(e["ID_ATA_ROTATION_RATE_RPM"].c_str());
            bool flash = number(d + "/removable").value_or(0) == 1;
            if (startsWith(b, "nvme")) k.kind = "nvme";
            else if (startsWith(b, "vd") || startsWith(b, "xvd") || k.model.find("QEMU") != string::npos || k.model.find("VBOX") != string::npos || k.model == "Virtual Disk") k.kind = "virtual";
            else if (startsWith(b, "mmcblk")) {
                k.kind = line(d + "/device/type") == "SD" ? "sd" : "ssd";
                k.removable = k.kind == "sd";
            } else if (k.usb && flash) k.kind = "usb"; // a USB stick says it is removable; a USB hard drive does not
            else k.kind = k.rotational ? "hdd" : "ssd";
            if (k.kind == "virtual") k.removable = false;
            k.tempPath = "";
            string hw = hwmonUnder(d + "/device");
            if (!hw.empty() && exists(hw + "/temp1_input")) k.tempPath = hw + "/temp1_input";
            disks.push_back(k);
        }
    }

    void sample() {
        double now = monotonic();
        for (auto &d : disks) {
            std::array<u64, 11> v{};
            string s = slurp(P("/sys/block/" + d.id + "/stat"));
            sscanf(s.c_str(), "%lu %lu %lu %lu %lu %lu %lu %lu %lu %lu", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7], &v[8], &v[9]);
            std::array<u64, 5> c{v[0] + v[4], v[2], v[6], v[3] + v[7], v[9]};
            d.totalRead = v[2] * 512.0;
            d.totalWrite = v[6] * 512.0;
            double dt = now - d.at;
            if (d.at > 0 && dt > 0 && c[0] >= d.prev[0] && c[1] >= d.prev[1] && c[2] >= d.prev[2]) {
                d.read = (c[1] - d.prev[1]) * 512.0 / dt;
                d.write = (c[2] - d.prev[2]) * 512.0 / dt;
                d.busy = std::min(100.0, (c[4] - d.prev[4]) / (dt * 10));
                u64 ios = c[0] - d.prev[0];
                if (ios) d.latency = double(c[3] - d.prev[3]) / ios;
            }
            d.prev = c;
            d.at = now;
            // The drive itself answers this one, and takes about 5 ms to.
            if (d.tempPath.empty()) d.temp = d.smart.temp;
            else if (monotonic() >= d.nextTemp) d.temp = milli(d.tempPath), d.nextTemp = monotonic() + 5;
        }
    }
};

// ── Network ─────────────────────────────────────────────────────────────────

struct Nic {
    string id, kind, model, vendor, driver, ip, mac; // kind: wifi | cable | mobile | vpn
    string state;                                    // up | nocable | off
    bool usb = false, virt = false;
    double rx = 0, tx = 0, totalRx = 0, totalTx = 0, at = 0;
    u64 prevRx = 0, prevTx = 0;
    Num speed, signal, mhz, latency; // Mb/s, dBm, MHz, ms
    string ssid, wifi;               // wifi: "4".."7"
    vector<string> addrs;
};

struct Network {
    vector<Nic> nics;

    void discover() {
        std::map<string, Nic> old;
        for (auto &n : nics) old[n.id] = n;
        nics.clear();
        for (auto &i : list(P("/sys/class/net"))) {
            if (i == "lo") continue;
            string d = P("/sys/class/net/" + i);
            Nic n;
            if (old.count(i)) n = old[i];
            n.id = i;
            string ue = slurp(d + "/uevent");
            bool hw = exists(d + "/device");
            if (exists(d + "/wireless") || exists(d + "/phy80211")) n.kind = "wifi";
            else if (hw) n.kind = startsWith(i, "ww") || ue.find("DEVTYPE=wwan") != string::npos ? "mobile" : "cable";
            else if (ue.find("DEVTYPE=wireguard") != string::npos || exists(d + "/tun_flags") || line(d + "/type") == "512") {
                // Virtual machines and containers plug their ends in as tap devices; a VPN is a tun.
                long flags = strtol(line(d + "/tun_flags").c_str(), nullptr, 16);
                if (flags & 2) continue;
                n.kind = "vpn";
            } else
                continue; // bridges, veth pairs and the like only repeat traffic
            n.driver = linkBase(d + "/device/driver");
            n.mac = line(d + "/address");
            string real = realPath(d + "/device");
            n.usb = real.find("/usb") != string::npos;
            n.virt = startsWith(n.driver, "virtio") || n.driver == "vmxnet3" || n.driver == "hv_netvsc" || n.driver == "e1000";
            auto e = udevProps("n" + line(d + "/ifindex"));
            n.vendor = e["ID_VENDOR_FROM_DATABASE"];
            n.model = e["ID_MODEL_FROM_DATABASE"];
            if (n.model.empty()) n.model = e["ID_MODEL"];
            nics.push_back(n);
        }
        auto rank = [](const Nic &n) { return n.kind == "vpn" ? 2 : n.kind == "mobile" ? 1 : 0; };
        std::stable_sort(nics.begin(), nics.end(), [&](const Nic &a, const Nic &b) { return rank(a) < rank(b); });
        addresses();
    }

    void addresses() {
        for (auto &n : nics) n.addrs.clear(), n.ip.clear();
        if (!ROOT.empty()) return;
        ifaddrs *a = nullptr;
        if (getifaddrs(&a)) return;
        for (auto *p = a; p; p = p->ifa_next) {
            if (!p->ifa_addr) continue;
            char b[INET6_ADDRSTRLEN] = "";
            int f = p->ifa_addr->sa_family;
            if (f == AF_INET) inet_ntop(f, &((sockaddr_in *)p->ifa_addr)->sin_addr, b, sizeof b);
            else if (f == AF_INET6) inet_ntop(f, &((sockaddr_in6 *)p->ifa_addr)->sin6_addr, b, sizeof b);
            else continue;
            for (auto &n : nics)
                if (n.id == p->ifa_name) {
                    n.addrs.push_back(b);
                    if (f == AF_INET && n.ip.empty()) n.ip = b;
                }
        }
        freeifaddrs(a);
    }

    void sample() {
        double now = monotonic();
        for (auto &n : nics) {
            string d = P("/sys/class/net/" + n.id);
            double rx = number(d + "/statistics/rx_bytes").value_or(0), tx = number(d + "/statistics/tx_bytes").value_or(0);
            double dt = now - n.at;
            if (n.at > 0 && dt > 0 && rx >= n.prevRx && tx >= n.prevTx) {
                n.rx = (rx - n.prevRx) / dt;
                n.tx = (tx - n.prevTx) / dt;
            }
            n.prevRx = (u64)rx;
            n.prevTx = (u64)tx;
            n.totalRx = rx;
            n.totalTx = tx;
            n.at = now;
            string oper = line(d + "/operstate");
            bool carrier = line(d + "/carrier") == "1";
            string state = n.kind == "vpn" ? (carrier || oper == "up" || oper == "unknown" ? "up" : "off")
                         : oper == "up" || (oper == "unknown" && carrier) ? "up"
                         : n.kind == "cable" ? "nocable" : "off";
            if (state != n.state) {
                n.state = state;
                addresses();
            }
            if (n.kind == "cable") {
                n.speed = number(d + "/speed");
                if (n.speed && *n.speed <= 0) n.speed = {};
            }
            if (n.state != "up") n.rx = n.tx = 0, n.latency = {}, n.signal = {};
        }
    }
};

// ── Batteries ───────────────────────────────────────────────────────────────

struct Battery {
    string id, model, technology, status;
    double percent = 0;
    Num energyNow, energyFull, energyDesign, power, temp, cycles, voltage;
    int limit = 100, limitFloor = 0;
    bool held = false;
};
struct Power {
    vector<Battery> bats;
    bool ac = false;
    double next = 0;

    // The nodes services/Battery.qml knows, in its order.
    static int chargeLimit(const string &d, const string &id, int &floor) {
        struct C { string path; char kind; string start; };
        const C list[] = {
            {d + "/charge_control_end_threshold", 'p', d + "/charge_control_start_threshold"},
            {d + "/charge_stop_threshold", 'p', d + "/charge_start_threshold"},
            {P("/sys/devices/platform/smapi/" + id + "/stop_charge_thresh"), 'p', P("/sys/devices/platform/smapi/" + id + "/start_charge_thresh")},
            {P("/sys/devices/platform/huawei-wmi/charge_control_thresholds"), 'l', ""},
            {P("/sys/devices/platform/lg-laptop/battery_care_limit"), 'p', ""},
            {P("/sys/devices/platform/sony-laptop/battery_care_limiter"), 'p', ""},
            {P("/sys/devices/platform/samsung/battery_life_extender"), 'b', ""},
        };
        for (auto &c : list) {
            string s = line(c.path);
            if (s.empty()) continue;
            auto parts = split(s, ' ');
            int v = c.kind == 'b' ? (s == "1" ? 80 : 100) : atoi((c.kind == 'l' ? parts.back() : parts[0]).c_str());
            if (v <= 0 || v > 100) v = 100;
            int start = c.kind == 'l' && parts.size() > 1 ? atoi(parts[0].c_str()) : c.start.empty() ? 0 : (int)number(c.start).value_or(0);
            floor = start > 0 && start < v ? start : std::max(0, v - 6);
            // Dell keeps the thresholds readable but only obeys them in its Custom mode.
            string types = line(d + "/charge_types");
            if (types.find("Custom") != string::npos && types.find("[Custom]") == string::npos) return 100;
            return v;
        }
        return 100;
    }

    // Every one of these files is a question to the firmware, milliseconds each, and the answers
    // move slowly.
    void sample(bool now = true) {
        if (!now && monotonic() < next) return;
        next = monotonic() + 3;
        bats.clear();
        ac = false;
        bool anyMains = false;
        for (auto &s : list(P("/sys/class/power_supply"))) {
            string d = P("/sys/class/power_supply/" + s), type = line(d + "/type");
            if (type == "Mains" || type == "USB") {
                anyMains = true;
                ac |= line(d + "/online") == "1";
                continue;
            }
            if (type != "Battery" || line(d + "/scope") == "Device" || line(d + "/present") == "0") continue;
            Battery b;
            b.id = s;
            b.model = line(d + "/model_name");
            b.technology = line(d + "/technology");
            b.status = line(d + "/status");
            Num volt = number(d + "/voltage_now"), design = number(d + "/voltage_min_design");
            b.voltage = volt ? Num{*volt / 1e6} : Num{};
            auto wh = [&](const char *energy, const char *charge) -> Num {
                if (Num e = number(d + "/" + energy)) return *e / 1e6;
                Num c = number(d + "/" + charge), v = design ? design : volt;
                return c && v ? Num{*c / 1e6 * *v / 1e6} : Num{};
            };
            b.energyNow = wh("energy_now", "charge_now");
            b.energyFull = wh("energy_full", "charge_full");
            b.energyDesign = wh("energy_full_design", "charge_full_design");
            Num p = number(d + "/power_now"), a = number(d + "/current_now");
            if (p) b.power = std::abs(*p) / 1e6;
            else if (a && volt) b.power = std::abs(*a) / 1e6 * *volt / 1e6;
            if (Num t = number(d + "/temp")) b.temp = *t / 10;
            b.cycles = number(d + "/cycle_count");
            if (b.cycles && *b.cycles <= 0) b.cycles = {};
            Num cap = number(d + "/capacity");
            b.percent = cap ? *cap : b.energyNow && b.energyFull && *b.energyFull > 0 ? *b.energyNow / *b.energyFull * 100 : 0;
            b.limit = chargeLimit(d, s, b.limitFloor);
            bats.push_back(b);
        }
        if (!anyMains)
            for (auto &b : bats) ac |= b.status == "Charging" || b.status == "Full";
        for (auto &b : bats)
            // Decided from the measured power, not the label: at the limit firmwares disagree on it.
            b.held = b.limit < 100 && ac && !(b.status == "Charging" && b.power.value_or(0) > 0.5) && b.percent >= b.limitFloor - 1 && b.percent <= b.limit + 2;
    }
};

// ── Processes ───────────────────────────────────────────────────────────────

enum Metric { CPU, MEM, GPU, DISK, NET, METRICS };
constexpr int SPAN = 60; // samples kept per program, one minute at the default pace

struct Proc {
    int pid = 0, ppid = 0, group = 0;
    uid_t uid = 0;
    char state = 'S';
    int threads = 0, nice = 0, cpuNo = 0;
    u64 start = 0, ticks = 0, io = 0;
    double at = 0; // of the last reading
    bool ioSeen = false, kernel = false, fresh = true, gone = false;
    string comm, exe, cmd;
    std::array<float, METRICS> v{};
    float shared = 0; // the part of its memory other processes may have too (libraries, buffers)
    vector<int> drm; // fds that are a GPU or an NPU
    std::map<string, DrmClient> clients;
    std::map<string, float> gpuBy, gpuNow, netBy; // per card (pci): eased and as read; per interface
};
struct Group {
    std::array<float, METRICS> v{}; // MEM: what each process has of its own, plus the shared part once
    float shared = 0;
    int threads = 0;
    vector<int> pids;
};
struct Trail {
    std::array<std::array<float, SPAN>, METRICS> v{};
    int at = 0, n = 0;
};

struct Processes {
    std::unordered_map<int, Proc> all;
    std::map<int, Group> groups;
    std::unordered_map<int, Trail> trails;
    std::unordered_map<u64, int> socketPid;
    std::unordered_map<u64, std::array<u64, 2>> socketBytes;
    vector<int> goneNow;
    std::map<string, GpuRead> cards; // out of fdinfo, by pci ("npu:accel0" for an NPU)
    std::map<string, std::set<int>> npuPids;
    double at = 0;
    u64 turn = 0;
    uid_t me = getuid();

    static string dirOf(const string &p) { return p.substr(0, p.rfind('/') + 1); }
    static bool sharedDir(const string &d) {
        static const std::set<string> generic{"", "/", "/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/", "/usr/local/bin/", "/usr/local/sbin/", "/usr/libexec/", "/usr/lib/", "/usr/lib64/"};
        return generic.count(d) || endsWith(d, "/.local/bin/") || endsWith(d, "/.cargo/bin/") || startsWith(d, "/nix/store/") || startsWith(d, "/run/current-system/");
    }
    // A child belongs to the program that started it when both are the same program: the same
    // file, or files of one private folder (a browser and its helpers).
    static bool sameProgram(const Proc &parent, const Proc &child) {
        if (parent.uid != child.uid || parent.kernel || child.kernel || parent.pid <= 1) return false;
        if (parent.exe.empty() || child.exe.empty()) return parent.comm == child.comm;
        if (parent.exe == child.exe) return true;
        string d = dirOf(parent.exe);
        return !sharedDir(d) && startsWith(child.exe, d);
    }

    void describe(int dir, Proc &p) {
        char b[PATH_MAX];
        ssize_t n = readlinkat(dir, "exe", b, sizeof b - 1);
        p.exe = n > 0 ? string(b, n) : "";
        if (endsWith(p.exe, " (deleted)")) p.exe.resize(p.exe.size() - 10);
        string s;
        slurp(dir, "cmdline", s);
        while (!s.empty() && s.back() == '\0') s.pop_back();
        for (char &c : s) if ((unsigned char)c < ' ') c = ' '; // separators, and line breaks inside an argument
        if (s.size() > 1024) s.resize(1024);
        p.cmd = s;
        p.fresh = true;
    }

    void fds(int dir, Proc &p) {
        for (auto it = socketPid.begin(); it != socketPid.end();) it = it->second == p.pid ? socketPid.erase(it) : std::next(it);
        p.drm.clear();
        int d = openat(dir, "fd", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (d < 0) return;
        DIR *dd = fdopendir(d);
        while (dirent *e = readdir(dd)) {
            if (e->d_name[0] == '.') continue;
            char b[128];
            ssize_t n = readlinkat(d, e->d_name, b, sizeof b - 1);
            if (n <= 0) continue;
            b[n] = 0;
            if (!strncmp(b, "/dev/dri/", 9) || !strncmp(b, "/dev/accel/", 11)) p.drm.push_back(atoi(e->d_name));
            else if (!strncmp(b, "socket:[", 8)) socketPid[strtoull(b + 8, nullptr, 10)] = p.pid;
        }
        closedir(dd);
    }

    void drmUse(int dir, Proc &p, double now) {
        std::map<string, DrmClient> cur;
        for (int fd : p.drm) {
            string s;
            if (!slurp(dir, ("fdinfo/" + std::to_string(fd)).c_str(), s)) continue;
            string pdev, client, driver;
            DrmClient c;
            for (auto &l : split(s, '\n')) {
                if (!startsWith(l, "drm-")) continue;
                size_t e = l.find(':');
                if (e == string::npos) continue;
                string k = l.substr(4, e - 4), v = trim(l.substr(e + 1));
                double x = strtod(v.c_str(), nullptr);
                if (k == "driver") driver = v;
                else if (k == "pdev") pdev = v;
                else if (k == "client-id") client = v;
                else if (startsWith(k, "engine-capacity")) continue;
                else if (startsWith(k, "engine-") || startsWith(k, "cycles-")) {
                    string n = k.substr(7);
                    if (startsWith(n, "npu")) c.npu += x;
                    else if (n == "render" || n == "gfx" || n == "rcs" || n == "ccs" || n == "compute" || n == "fragment" || n == "gpu") c.render = std::max(c.render, x);
                    else if (startsWith(n, "enc")) c.enc += x;
                    else if (startsWith(n, "dec") || n == "jpeg") c.dec += x;
                    else if (startsWith(n, "video") || n == "vcs" || n == "vecs") c.video = std::max(c.video, x);
                } else if (startsWith(k, "total-cycles-")) c.total = std::max(c.total, x);
                else if (startsWith(k, "resident-") || startsWith(k, "memory-")) c.memory += x * (v.find("MiB") != string::npos ? 1048576 : v.find("KiB") != string::npos ? 1024 : 1);
            }
            if (driver.empty()) continue;
            if (pdev.empty()) pdev = driver;
            c.at = now;
            cur.emplace(pdev + "|" + client, c); // the same client through two fds counts once
        }
        for (auto &[key, c] : cur) {
            string pdev = key.substr(0, key.find('|'));
            bool npu = false;
            for (auto &a : npuPci)
                if (a.first == pdev) npu = true, pdev = "npu:" + a.second;
            GpuRead &r = cards[pdev];
            if (npu) npuPids[pdev].insert(p.pid), r.memPid[p.pid] += c.memory;
            r.vramUsed = r.vramUsed.value_or(0) + c.memory;
            auto o = p.clients.find(key);
            if (o == p.clients.end()) continue;
            double span = c.total > 0 ? c.total - o->second.total : (c.at - o->second.at) * 1e9;
            if (span <= 0) continue;
            auto pct = [&](double a, double b) { return a > b ? std::min(100.0, (a - b) / span * 100) : 0.0; };
            double render = pct(c.render, o->second.render);
            r.usage = r.usage.value_or(0) + (npu ? pct(c.npu, o->second.npu) : render);
            if (c.enc) r.enc = r.enc.value_or(0) + pct(c.enc, o->second.enc);
            if (c.dec) r.dec = r.dec.value_or(0) + pct(c.dec, o->second.dec);
            if (c.video) r.video = r.video.value_or(0) + pct(c.video, o->second.video);
            if (!npu) p.gpuNow[pdev] += (float)render;
        }
        p.clients = std::move(cur);
    }
    vector<std::pair<string, string>> npuPci; // pci → accel id

    // Bytes of every TCP connection, asked of the kernel in one dump. UDP (QUIC, calls) has no
    // such counter without root, so a program may move more than this says.
    void sockets(const vector<Nic> &nics, double dt) {
        if (!ROOT.empty()) return;
        int s = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG);
        if (s < 0) return;
        timeval tv{0, 200000};
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        std::map<string, string> iface;
        for (auto &n : nics)
            for (auto &a : n.addrs) iface[a] = n.id;
        std::unordered_map<u64, std::array<u64, 2>> next;
        static thread_local vector<char> buf(1 << 17);
        for (int fam : {AF_INET, AF_INET6}) {
            struct { nlmsghdr h; inet_diag_req_v2 r; } q{};
            q.h.nlmsg_len = sizeof q;
            q.h.nlmsg_type = SOCK_DIAG_BY_FAMILY;
            q.h.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP;
            q.r.sdiag_family = fam;
            q.r.sdiag_protocol = IPPROTO_TCP;
            q.r.idiag_states = ~((1u << 10 /* LISTEN */) | (1u << 6 /* TIME_WAIT */) | (1u << 12 /* NEW_SYN_RECV */));
            q.r.idiag_ext = 1 << (INET_DIAG_INFO - 1);
            if (send(s, &q, sizeof q, 0) < 0) continue;
            for (bool done = false; !done;) {
                ssize_t n = recv(s, buf.data(), buf.size(), 0);
                if (n <= 0) break;
                size_t left = n;
                for (auto *h = (nlmsghdr *)buf.data(); NLMSG_OK(h, left); h = NLMSG_NEXT(h, left)) {
                    if (h->nlmsg_type == NLMSG_DONE || h->nlmsg_type == NLMSG_ERROR) {
                        done = true;
                        break;
                    }
                    auto *m = (inet_diag_msg *)NLMSG_DATA(h);
                    if (!m->idiag_inode) continue;
                    char a[INET6_ADDRSTRLEN];
                    inet_ntop(fam, m->id.idiag_src, a, sizeof a);
                    string src = startsWith(a, "::ffff:") ? a + 7 : a;
                    if (src == "::1" || startsWith(src, "127.")) continue;
                    int len = h->nlmsg_len - NLMSG_LENGTH(sizeof *m);
                    for (auto *x = (rtattr *)(m + 1); RTA_OK(x, len); x = RTA_NEXT(x, len)) {
                        if (x->rta_type != INET_DIAG_INFO) continue;
                        tcp_info ti{};
                        memcpy(&ti, RTA_DATA(x), std::min<size_t>(sizeof ti, RTA_PAYLOAD(x)));
                        std::array<u64, 2> now{ti.tcpi_bytes_received, ti.tcpi_bytes_acked};
                        next[m->idiag_inode] = now;
                        auto o = socketBytes.find(m->idiag_inode);
                        auto who = socketPid.find(m->idiag_inode);
                        if (who == socketPid.end() || dt <= 0) continue;
                        auto pr = all.find(who->second);
                        if (pr == all.end()) continue;
                        u64 was = o == socketBytes.end() ? now[0] + now[1] : o->second[0] + o->second[1];
                        double rate = now[0] + now[1] > was ? (now[0] + now[1] - was) / dt : 0;
                        pr->second.v[NET] += (float)rate;
                        auto i = iface.find(src);
                        if (rate > 0 && i != iface.end()) pr->second.netBy[i->second] += (float)rate;
                    }
                }
            }
        }
        close(s);
        socketBytes = std::move(next);
    }

    void sample(int cpus, bool io, const vector<Nic> *nics, bool gpu, const vector<Gpu> &cardsNow) {
        double now = monotonic(), dt = at > 0 ? now - at : 0;
        static const long hz = sysconf(_SC_CLK_TCK), page = sysconf(_SC_PAGESIZE);
        turn++;
        for (auto &[pid, p] : all) p.gone = true;
        cards.clear();
        npuPids.clear();
        string s;
        int root = open(P("/proc").c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (root < 0) return;
        DIR *d = fdopendir(dup(root));
        while (dirent *e = readdir(d)) {
            if (!isdigit((unsigned char)e->d_name[0])) continue;
            int pid = atoi(e->d_name);
            // Hundreds of kernel threads that hardly ever do anything: a quarter of them a turn.
            if (auto k = all.find(pid); k != all.end() && k->second.kernel && dt > 0 && pid % 4 != (int)(turn % 4)) {
                k->second.gone = false;
                continue;
            }
            int dir = openat(root, e->d_name, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
            if (dir < 0) continue;
            if (!slurp(dir, "stat", s)) {
                close(dir);
                continue;
            }
            size_t a = s.find('('), b = s.rfind(')');
            if (a == string::npos || b == string::npos) {
                close(dir);
                continue;
            }
            char st = 'S';
            int ppid = 0, threads = 0, cpuNo = 0;
            long nice = 0, rss = 0;
            u64 ut = 0, stt = 0, start = 0;
            unsigned long flags = 0;
            sscanf(s.c_str() + b + 1, " %c %d %*d %*d %*d %*d %lu %*u %*u %*u %*u %lu %lu %*d %*d %*d %ld %d %*d %lu %*u %ld %*u %*u %*u %*u %*u %*u %*u %*u %*u %*u %*u %*u %*u %*d %d",
                   &st, &ppid, &flags, &ut, &stt, &nice, &threads, &start, &rss, &cpuNo);
            string comm = s.substr(a + 1, b - a - 1);
            auto it = all.find(pid);
            bool isNew = it == all.end() || it->second.start != start;
            if (isNew) it = all.insert_or_assign(pid, Proc{}).first;
            Proc &p = it->second;
            p.gone = false;
            p.pid = pid;
            if (p.ppid != ppid) p.ppid = ppid, p.fresh = true; // its parent ended
            p.state = st;
            p.threads = threads;
            p.nice = (int)nice;
            p.cpuNo = cpuNo;
            if (isNew || p.comm != comm) {
                struct stat sb{};
                fstat(dir, &sb);
                p.uid = sb.st_uid;
                p.start = start;
                p.comm = comm;
                p.kernel = flags & 0x00200000; // PF_KTHREAD
                describe(dir, p);
            }
            u64 ticks = ut + stt;
            double span = p.at > 0 ? now - p.at : 0;
            p.at = now;
            float cpu = !isNew && dt > 0 && span > 0 && ticks >= p.ticks ? float((ticks - p.ticks) * 100.0 / hz / span / std::max(1, cpus)) : 0;
            // Half the last value: a rank that changes every second cannot be read.
            p.v[CPU] = isNew || dt <= 0 ? cpu : 0.5f * p.v[CPU] + 0.5f * cpu;
            if (p.v[CPU] < 0.005f) p.v[CPU] = 0;
            p.ticks = ticks;
            p.v[GPU] = p.v[NET] = 0;
            p.netBy.clear();
            p.v[MEM] = p.shared = 0;
            p.gpuNow.clear();
            if (!p.kernel) {
                long res = 0, shared = 0;
                if (slurp(dir, "statm", s)) sscanf(s.c_str(), "%*d %ld %ld", &res, &shared);
                // Resident memory, the figure of btop, top and ps.
                p.v[MEM] = float((double)res * page);
                p.shared = float((double)std::min(res, shared) * page);
                bool mine = p.uid == me || me == 0;
                if (io && mine && slurp(dir, "io", s)) {
                    u64 r = 0, w = 0, c = 0;
                    if (size_t k = s.find("\nread_bytes:"); k != string::npos) r = strtoull(s.c_str() + k + 12, nullptr, 10);
                    if (size_t k = s.find("\nwrite_bytes:"); k != string::npos) w = strtoull(s.c_str() + k + 13, nullptr, 10);
                    if (size_t k = s.find("cancelled_write_bytes:"); k != string::npos) c = strtoull(s.c_str() + k + 22, nullptr, 10);
                    u64 sum = r + (w > c ? w - c : 0);
                    float rate = p.ioSeen && dt > 0 && sum >= p.io ? float((sum - p.io) / dt) : 0;
                    p.v[DISK] = p.ioSeen ? 0.5f * p.v[DISK] + 0.5f * rate : 0;
                    if (p.v[DISK] < 1) p.v[DISK] = 0;
                    p.io = sum;
                    p.ioSeen = true;
                } else if (!io)
                    p.ioSeen = false, p.v[DISK] = 0;
                if (mine && (gpu || nics)) {
                    // Walking the open files is the dear part: an eighth of the programs a turn.
                    if (isNew || dt <= 0 || pid % 8 == (int)(turn % 8)) fds(dir, p);
                    if (gpu && !p.drm.empty()) drmUse(dir, p, now);
                }
            }
            close(dir);
        }
        closedir(d);
        close(root);
        if (nics) sockets(*nics, dt);
        for (auto &g : cardsNow)
            if (g.driver == "nvidia")
                for (auto &[pid, v] : g.r.perPid)
                    if (auto it = all.find(pid); it != all.end()) it->second.gpuNow[g.pci] = v;
        // Programs draw in bursts: read raw, one that paints every other second would jump between the
        // top of the list and its end. A third of the new reading a turn is a rank one can follow.
        for (auto &[pid, p] : all) {
            for (auto &[c, v] : p.gpuNow) p.gpuBy.try_emplace(c, 0.f);
            for (auto i = p.gpuBy.begin(); i != p.gpuBy.end();) {
                auto n = p.gpuNow.find(i->first);
                i->second = 0.67f * i->second + 0.33f * (n == p.gpuNow.end() ? 0.f : n->second);
                if (i->second < 0.05f) i = p.gpuBy.erase(i);
                else p.v[GPU] = std::max(p.v[GPU], i->second), ++i;
            }
        }
        for (auto &[k, r] : cards)
            for (Num *x : {&r.usage, &r.enc, &r.dec, &r.video})
                if (*x) *x = std::min(100.0, **x);
        for (auto it = all.begin(); it != all.end();)
            if (it->second.gone) {
                goneNow.push_back(it->first);
                for (auto s = socketPid.begin(); s != socketPid.end();) s = s->second == it->first ? socketPid.erase(s) : std::next(s);
                it = all.erase(it);
            } else
                ++it;
        at = now;
        gather();
    }

    void gather() {
        groups.clear();
        for (auto &[pid, p] : all) {
            int root = pid;
            for (int hop = 0; hop < 32; hop++) {
                auto c = all.find(root), up = all.find(c->second.ppid);
                if (up == all.end() || !sameProgram(up->second, c->second)) break;
                root = up->first;
            }
            if (p.group != root) p.group = root, p.fresh = true;
            Group &g = groups[root];
            for (int m = 0; m < METRICS; m++) g.v[m] += m == MEM ? p.v[m] - p.shared : p.v[m];
            g.shared = std::max(g.shared, p.shared);
            g.threads += p.threads;
            g.pids.push_back(pid);
        }
        for (auto &[root, g] : groups) {
            g.v[GPU] = std::min(100.f, g.v[GPU]);
            g.v[MEM] += g.shared;
            std::sort(g.pids.begin(), g.pids.end());
            if (all[root].kernel) continue;
            Trail &t = trails[root];
            for (int m = 0; m < METRICS; m++) t.v[m][t.at] = g.v[m];
            t.at = (t.at + 1) % SPAN;
            t.n = std::min(SPAN, t.n + 1);
        }
        for (auto it = trails.begin(); it != trails.end();) it = groups.count(it->first) ? std::next(it) : trails.erase(it);
    }

    template <class F> vector<std::pair<int, float>> top(F value, size_t n) const {
        vector<std::pair<int, float>> v;
        for (auto &[root, g] : groups) {
            float x = 0;
            for (int pid : g.pids) x += value(all.at(pid));
            if (x > 0) v.push_back({root, x});
        }
        return best(std::move(v), n);
    }
    vector<std::pair<int, float>> topMemory(size_t n) const {
        vector<std::pair<int, float>> v;
        for (auto &[root, g] : groups)
            if (g.v[MEM] > 0) v.push_back({root, g.v[MEM]});
        return best(std::move(v), n);
    }
    static vector<std::pair<int, float>> best(vector<std::pair<int, float>> v, size_t n) {
        n = std::min(n, v.size());
        std::partial_sort(v.begin(), v.begin() + n, v.end(), [](auto &a, auto &b) { return a.second > b.second; });
        v.resize(n);
        return v;
    }
};

// ── Slow work, away from the ticks ──────────────────────────────────────────

struct Link {
    string ssid, wifi;
    Num signal, rate, mhz;
};
struct Slow {
    std::mutex lock;
    std::condition_variable wake;
    std::thread worker;
    bool quit = false, now = false;
    std::atomic<bool> ping{false};
    vector<string> disks, wifi, up; // what to ask about
    // answers
    std::map<string, vector<Volume>> volumes;
    std::map<string, Smart> smart;
    std::map<string, Link> links;
    std::map<string, Num> latency;
    std::atomic<int> version{0};

    void start() { worker = std::thread([this] { loop(); }); }
    void stop() {
        {
            std::lock_guard<std::mutex> g(lock);
            quit = true;
        }
        wake.notify_all();
        if (worker.joinable()) worker.join();
    }
    void refresh() {
        {
            std::lock_guard<std::mutex> g(lock);
            now = true;
        }
        wake.notify_all();
    }

    static std::map<string, vector<Volume>> space() {
        std::map<string, vector<Volume>> out;
        for (auto &m : mounts()) {
            std::set<string> under;
            disksUnder(m.kname, under);
            struct statvfs v{};
            if (under.empty() || statvfs(m.target.c_str(), &v) || !v.f_blocks) continue;
            Volume x{m.target, "", m.fs, (double)v.f_blocks * v.f_frsize, (double)v.f_bavail * v.f_frsize};
            x.label = udevProps("b" + line(P("/sys/class/block/" + m.kname + "/dev")))["ID_FS_LABEL"];
            for (auto &d : under) out[d].push_back(x);
        }
        for (auto &[d, v] : out)
            std::sort(v.begin(), v.end(), [](auto &a, auto &b) { return a.mount < b.mount; });
        return out;
    }

    static GVariant *prop(GDBusConnection *c, const string &path, const char *iface) {
        GVariant *r = g_dbus_connection_call_sync(c, "org.freedesktop.UDisks2", path.c_str(), "org.freedesktop.DBus.Properties", "GetAll",
                                                  g_variant_new("(s)", iface), G_VARIANT_TYPE("(a{sv})"), G_DBUS_CALL_FLAGS_NONE, 3000, nullptr, nullptr);
        if (!r) return nullptr;
        GVariant *d = g_variant_get_child_value(r, 0);
        g_variant_unref(r);
        return d;
    }
    static string drivePath(GDBusConnection *c, const string &disk) {
        string out;
        if (GVariant *b = prop(c, "/org/freedesktop/UDisks2/block_devices/" + disk, "org.freedesktop.UDisks2.Block")) {
            const char *p = nullptr;
            if (g_variant_lookup(b, "Drive", "&o", &p) && strlen(p) > 1) out = p;
            g_variant_unref(b);
        }
        return out;
    }
    static Smart health(GDBusConnection *c, const string &disk) {
        Smart s;
        string drive = drivePath(c, disk);
        if (drive.empty()) return s;
        if (GVariant *d = prop(c, drive, "org.freedesktop.UDisks2.Drive")) {
            gboolean a = 0, b = 0;
            g_variant_lookup(d, "Ejectable", "b", &a);
            g_variant_lookup(d, "CanPowerOff", "b", &b);
            s.ejectable = a || b;
            g_variant_unref(d);
        }
        if (GVariant *n = prop(c, drive, "org.freedesktop.UDisks2.NVMe.Controller")) {
            guint16 t = 0;
            guint64 h = 0, updated = 0;
            g_variant_lookup(n, "SmartUpdated", "t", &updated);
            if (updated) {
                s.known = true;
                if (g_variant_lookup(n, "SmartPowerOnHours", "t", &h)) s.hours = h;
                if (g_variant_lookup(n, "SmartTemperature", "q", &t) && t) s.temp = t - 273.0;
                if (GVariant *w = g_variant_lookup_value(n, "SmartCriticalWarning", G_VARIANT_TYPE_STRING_ARRAY)) {
                    s.failing = g_variant_n_children(w) > 0;
                    g_variant_unref(w);
                }
                GVariant *r = g_dbus_connection_call_sync(c, "org.freedesktop.UDisks2", drive.c_str(), "org.freedesktop.UDisks2.NVMe.Controller", "SmartGetAttributes",
                                                          g_variant_new_parsed("({'auth.no_user_interaction': <true>},)"), G_VARIANT_TYPE("(a{sv})"), G_DBUS_CALL_FLAGS_NONE, 3000, nullptr, nullptr);
                if (r) {
                    GVariant *a = g_variant_get_child_value(r, 0);
                    if (GVariant *u = g_variant_lookup_value(a, "percent_used", nullptr)) {
                        double used = g_variant_is_of_type(u, G_VARIANT_TYPE_BYTE) ? g_variant_get_byte(u) : g_variant_is_of_type(u, G_VARIANT_TYPE_UINT16) ? g_variant_get_uint16(u) : 0;
                        s.life = std::max(0.0, 100 - used);
                        g_variant_unref(u);
                    }
                    g_variant_unref(a);
                    g_variant_unref(r);
                }
            }
            g_variant_unref(n);
        }
        if (GVariant *a = prop(c, drive, "org.freedesktop.UDisks2.Drive.Ata")) {
            gboolean enabled = 0, failing = 0;
            guint64 secs = 0, updated = 0;
            gint64 bad = -1;
            double k = 0;
            g_variant_lookup(a, "SmartEnabled", "b", &enabled);
            g_variant_lookup(a, "SmartUpdated", "t", &updated);
            if (enabled && updated) {
                s.known = true;
                g_variant_lookup(a, "SmartFailing", "b", &failing);
                s.failing = failing;
                if (g_variant_lookup(a, "SmartNumBadSectors", "x", &bad) && bad >= 0) s.badSectors = bad;
                if (g_variant_lookup(a, "SmartPowerOnSeconds", "t", &secs)) s.hours = secs / 3600.0;
                if (g_variant_lookup(a, "SmartTemperature", "d", &k) && k > 0) s.temp = k - 273.15;
            }
            g_variant_unref(a);
        }
        return s;
    }

    static Link wifiLink(const string &dev) {
        Link l;
        for (auto &raw : split(capture({"iw", "dev", dev, "link"}, 2000), '\n')) {
            string s = trim(raw);
            if (startsWith(s, "SSID: ")) {
                // iw writes bytes outside ASCII as \xNN
                string v = s.substr(6), o;
                for (size_t i = 0; i < v.size(); i++)
                    if (v[i] == '\\' && i + 3 < v.size() && v[i + 1] == 'x') o += (char)strtol(v.substr(i + 2, 2).c_str(), nullptr, 16), i += 3;
                    else o += v[i];
                l.ssid = o;
            } else if (startsWith(s, "freq: ")) l.mhz = strtod(s.c_str() + 6, nullptr);
            else if (startsWith(s, "signal: ")) l.signal = strtod(s.c_str() + 8, nullptr);
            else if (startsWith(s, "rx bitrate: ") || startsWith(s, "tx bitrate: ")) {
                l.rate = std::max(l.rate.value_or(0), strtod(s.c_str() + 12, nullptr));
                string w = s.find("EHT") != string::npos ? "7" : s.find("HE-") != string::npos ? "6" : s.find("VHT") != string::npos ? "5" : s.find("MCS") != string::npos ? "4" : "";
                if (w > l.wifi) l.wifi = w;
            }
        }
        if (l.wifi == "6" && l.mhz.value_or(0) > 5925) l.wifi = "6E";
        if (!l.signal) // no iw here: the kernel's own table still has the level
            for (auto &r : split(slurp(P("/proc/net/wireless")), '\n')) {
                string s = trim(r);
                if (startsWith(s, dev + ":")) {
                    double q = 0, lvl = 0;
                    if (sscanf(s.c_str() + dev.size() + 1, " %*x %lf. %lf", &q, &lvl) == 2) l.signal = lvl > 0 ? lvl - 256 : lvl;
                }
            }
        return l;
    }

    // To the router of that interface, never beyond the local network.
    static Num pingRouter(const string &dev) {
        in_addr gw{};
        for (auto &l : split(slurp("/proc/net/route"), '\n')) {
            char i[64];
            unsigned dst, g;
            if (sscanf(l.c_str(), "%63s %x %x", i, &dst, &g) == 3 && dev == i && dst == 0 && g) gw.s_addr = g;
        }
        if (!gw.s_addr) return {};
        int s = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, IPPROTO_ICMP);
        if (s < 0) return {};
        timeval tv{1, 0};
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        sockaddr_in a{};
        a.sin_family = AF_INET;
        a.sin_addr = gw;
        icmphdr h{};
        h.type = ICMP_ECHO;
        double t = monotonic();
        Num out;
        char b[64];
        if (sendto(s, &h, sizeof h, 0, (sockaddr *)&a, sizeof a) > 0 && recv(s, b, sizeof b, 0) > 0) out = (monotonic() - t) * 1000;
        close(s);
        return out;
    }

    void loop() {
        GDBusConnection *bus = ROOT.empty() ? g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr) : nullptr;
        if (bus) g_dbus_connection_set_exit_on_close(bus, FALSE);
        double nextSpace = 0, nextSmart = 0, nextLink = 0, nextPing = 0;
        while (true) {
            vector<string> d, w, u;
            {
                std::unique_lock<std::mutex> g(lock);
                wake.wait_for(g, std::chrono::seconds(ping ? 3 : 10), [&] { return quit || now; });
                if (quit) break;
                if (now) nextSpace = nextSmart = nextLink = nextPing = 0;
                now = false;
                d = disks, w = wifi, u = up;
            }
            double t = monotonic();
            if (t >= nextSpace) {
                nextSpace = t + 10;
                auto v = space();
                std::lock_guard<std::mutex> g(lock);
                volumes = std::move(v);
                version++;
            }
            if (t >= nextLink) {
                nextLink = t + (ping ? 5 : 30);
                std::map<string, Link> l;
                for (auto &i : w) l[i] = wifiLink(i);
                std::lock_guard<std::mutex> g(lock);
                links = std::move(l);
            }
            if (ping && t >= nextPing) {
                nextPing = t + 3;
                std::map<string, Num> l;
                for (auto &i : u) l[i] = pingRouter(i);
                std::lock_guard<std::mutex> g(lock);
                latency = std::move(l);
            }
            if (bus && t >= nextSmart) {
                nextSmart = t + 60;
                std::map<string, Smart> s;
                for (auto &i : d) s[i] = health(bus, i);
                std::lock_guard<std::mutex> g(lock);
                smart = std::move(s);
                version++;
            }
        }
        if (bus) g_object_unref(bus);
    }

    // Unmounts every volume of the disk, then lets go of it.
    static string eject(const string &disk, const vector<Volume> &) {
        GDBusConnection *c = g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr);
        if (!c) return "no-bus";
        string error;
        auto call = [&](const string &path, const char *iface, const char *method) {
            GError *e = nullptr;
            GVariant *r = g_dbus_connection_call_sync(c, "org.freedesktop.UDisks2", path.c_str(), iface, method, g_variant_new_parsed("(@a{sv} {},)"), nullptr, G_DBUS_CALL_FLAGS_NONE, 60000, nullptr, &e);
            if (r) g_variant_unref(r);
            if (e) {
                g_dbus_error_strip_remote_error(e);
                error = e->message;
                g_error_free(e);
                return false;
            }
            return true;
        };
        string drive = drivePath(c, disk);
        bool ok = !drive.empty();
        if (!ok) error = "unknown disk";
        for (auto &m : mounts()) {
            std::set<string> under;
            disksUnder(m.kname, under);
            if (ok && under.count(disk)) ok = call("/org/freedesktop/UDisks2/block_devices/" + m.kname, "org.freedesktop.UDisks2.Filesystem", "Unmount");
        }
        if (ok) {
            gboolean off = 0, ej = 0;
            if (GVariant *d = prop(c, drive, "org.freedesktop.UDisks2.Drive")) {
                g_variant_lookup(d, "CanPowerOff", "b", &off);
                g_variant_lookup(d, "Ejectable", "b", &ej);
                g_variant_unref(d);
            }
            if (off) ok = call(drive, "org.freedesktop.UDisks2.Drive", "PowerOff");
            else if (ej) ok = call(drive, "org.freedesktop.UDisks2.Drive", "Eject");
        }
        g_object_unref(c);
        return ok ? "" : error.empty() ? "failed" : error;
    }
};

// ── History ─────────────────────────────────────────────────────────────────

// One line a minute, one file a day, eight days kept:
//   time|cpu %|memory|npu %|id=gpu %;…|id=read,written;…|id=down,up;…|level,W,status,energy|profile
// Whoever holds the lock writes: the shell's recorder, or the app while there is none.
struct History {
    string dir;
    int lockFd = -1;
    vector<string> pending;
    double lastFlush = 0;
    // for deltas
    std::array<u64, 2> cpuPrev{};
    std::map<string, std::array<double, 2>> diskPrev, netPrev;

    bool acquire() {
        if (lockFd >= 0) return true;
        if (dir.empty()) return false;
        g_mkdir_with_parents(dir.c_str(), 0700);
        int fd = open((dir + "/lock").c_str(), O_RDWR | O_CREAT | O_CLOEXEC, 0600);
        if (fd < 0) return false;
        if (flock(fd, LOCK_EX | LOCK_NB)) {
            close(fd);
            return false;
        }
        lockFd = fd;
        string pid = std::to_string(getpid()) + "\n";
        if (ftruncate(fd, 0) || pwrite(fd, pid.data(), pid.size(), 0) < 0) return true;
        return true;
    }
    // Asks another writer for what it still holds in memory.
    void askFlush() {
        if (lockFd >= 0) return flush();
        int fd = open((dir + "/lock").c_str(), O_RDWR | O_CLOEXEC);
        if (fd < 0) return;
        if (flock(fd, LOCK_SH | LOCK_NB) == 0) { // nobody holds it: the pid in it is stale
            close(fd);
            return;
        }
        close(fd);
        int pid = atoi(line(dir + "/lock").c_str());
        if (pid > 1 && line("/proc/" + std::to_string(pid) + "/comm") == "sysmon" && kill(pid, SIGUSR1) == 0) usleep(40000);
    }
    static string dayFile(time_t t) {
        tm l{};
        localtime_r(&t, &l);
        char b[32];
        strftime(b, sizeof b, "%Y%m%d.log", &l);
        return b;
    }
    void flush() {
        lastFlush = monotonic();
        if (pending.empty()) return;
        std::map<string, string> files;
        for (auto &l : pending) files[dayFile(atol(l.c_str()))] += l + "\n";
        pending.clear();
        for (auto &[f, text] : files) {
            int fd = open((dir + "/" + f).c_str(), O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
            if (fd < 0) continue;
            if (write(fd, text.data(), text.size()) < 0) perror("sysmon: history");
            close(fd);
        }
        string oldest = dayFile(time(nullptr) - 8 * 86400);
        for (auto &f : list(dir))
            if (f.size() == 12 && endsWith(f, ".log") && isdigit((unsigned char)f[0]) && f < oldest) unlink((dir + "/" + f).c_str());
    }

    static string profile() {
        static double next = 0;
        static string known;
        if (monotonic() < next) return known;
        next = monotonic() + 3;
        return known = readProfile();
    }
    static string readProfile() {
        string p = line(P("/sys/firmware/acpi/platform_profile"));
        if (p.empty()) p = line(P("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference"));
        return p == "low-power" || p == "quiet" || p == "cool" || p == "power" || p == "balance_power" ? "eco" : p == "performance" || p == "balanced-performance" ? "perf" : "bal";
    }

    // The processor's average over the whole minute, or nothing on the first call.
    Num add(Graphics &gfx, const Disks &disks, const Network &net, const Power &power, const Memory &mem) {
        auto all = Cpu::parse(slurp(P("/proc/stat")).c_str() + 4);
        bool first = cpuPrev[1] == 0;
        double cpu = Cpu::pct(cpuPrev, all);
        cpuPrev = all;
        char b[160];
        string l;
        snprintf(b, sizeof b, "%ld|%.1f|%.0f|", (long)time(nullptr), cpu, mem.used);
        l = b;
        if (!gfx.npus.empty() && gfx.npus[0].usage) snprintf(b, sizeof b, "%.1f", *gfx.npus[0].usage), l += b;
        l += '|';
        for (auto &g : gfx.gpus)
            if (g.r.usage) snprintf(b, sizeof b, "%s=%.1f;", g.id.c_str(), *g.r.usage), l += b;
        l += '|';
        auto deltas = [&](std::map<string, std::array<double, 2>> &prev, const string &id, double x, double y) {
            auto o = prev.find(id);
            if (o != prev.end() && x >= o->second[0] && y >= o->second[1] && (x > o->second[0] || y > o->second[1]))
                snprintf(b, sizeof b, "%s=%.0f,%.0f;", id.c_str(), x - o->second[0], y - o->second[1]), l += b;
            prev[id] = {x, y};
        };
        for (auto &d : disks.disks) deltas(diskPrev, d.id, d.totalRead, d.totalWrite);
        l += '|';
        for (auto &n : net.nics) deltas(netPrev, n.id, n.totalRx, n.totalTx);
        l += '|';
        if (!power.bats.empty()) {
            double now = 0, full = 0, w = 0, pct = 0;
            for (auto &x : power.bats) now += x.energyNow.value_or(0), full += x.energyFull.value_or(0), w += x.power.value_or(0), pct += x.percent;
            snprintf(b, sizeof b, "%.1f,%.2f,%c,%.2f", full > 0 ? now / full * 100 : pct / power.bats.size(), w, power.ac ? 'A' : 'B', now), l += b;
        }
        l += '|' + profile();
        if (first) return {};
        pending.push_back(l);
        if (monotonic() - lastFlush >= 300) flush();
        return cpu;
    }

    struct Entry {
        time_t t = 0;
        double cpu = 0, mem = 0;
        Num npu, bat, watts;
        bool ac = false;
        string profile;
        std::map<string, double> gpu;
        std::map<string, std::array<double, 2>> disk, net;
    };
    vector<Entry> read(int days) {
        vector<Entry> out;
        time_t now = time(nullptr);
        for (int i = days; i >= 0; i--)
            for (auto &l : split(slurp(dir + "/" + dayFile(now - i * 86400L)), '\n')) {
                vector<string> f(1);
                for (char c : l)
                    if (c == '|') f.emplace_back();
                    else f.back() += c;
                if (f.size() < 9) continue;
                Entry e;
                e.t = atol(f[0].c_str());
                if (e.t > now + 60 || (!out.empty() && e.t < out.back().t)) continue;
                e.cpu = atof(f[1].c_str());
                e.mem = atof(f[2].c_str());
                if (!f[3].empty()) e.npu = atof(f[3].c_str());
                for (auto &x : split(f[4], ';'))
                    if (size_t q = x.find('='); q != string::npos) e.gpu[x.substr(0, q)] = atof(x.c_str() + q + 1);
                for (int k : {5, 6})
                    for (auto &x : split(f[k], ';')) {
                        size_t q = x.find('=');
                        double a = 0, c = 0;
                        if (q != string::npos && sscanf(x.c_str() + q + 1, "%lf,%lf", &a, &c) == 2) (k == 5 ? e.disk : e.net)[x.substr(0, q)] = {a, c};
                    }
                double pct, w;
                char st;
                if (sscanf(f[7].c_str(), "%lf,%lf,%c", &pct, &w, &st) == 3) e.bat = pct, e.watts = w, e.ac = st == 'A';
                e.profile = f[8];
                out.push_back(std::move(e));
            }
        return out;
    }

    // 60 buckets ending now for the range; plus the days, today's hours of battery and the draw of
    // each power profile, which do not depend on it.
    void answer(const string &range) {
        askFlush();
        auto all = read(7);
        const int N = 60;
        time_t now = time(nullptr);
        long step = range == "24h" ? 1440 : 60;
        struct Acc { double sum = 0; int n = 0; };
        using Row = std::array<Acc, N>;
        Row cpu, mem, npu;
        std::map<string, Row> gpu;
        std::map<string, std::array<Row, 2>> disk, net;
        std::map<string, std::array<Acc, 1>> draw;
        std::array<Num, 24> hours;
        std::map<string, std::array<double, 2>> diskDay;
        std::map<string, std::map<int, double>> netDays; // days ago → bytes
        tm lt{};
        localtime_r(&now, &lt);
        tm mid = lt;
        mid.tm_hour = mid.tm_min = mid.tm_sec = 0;
        time_t midnight = mktime(&mid);
        for (auto &e : all) {
            long k = N - 1 - (now - e.t) / step;
            if (k >= 0 && k < N) {
                auto put = [&](Row &r, double v) { r[k].sum += v, r[k].n++; };
                put(cpu, e.cpu);
                put(mem, e.mem);
                if (e.npu) put(npu, *e.npu);
                for (auto &[id, v] : e.gpu) put(gpu[id], v);
                for (auto &[id, v] : e.disk) put(disk[id][0], v[0] / 60), put(disk[id][1], v[1] / 60);
                for (auto &[id, v] : e.net) put(net[id][0], v[0] / 60), put(net[id][1], v[1] / 60);
            }
            if (e.bat && !e.ac && e.watts.value_or(0) > 0.5) draw[e.profile][0].sum += *e.watts, draw[e.profile][0].n++;
            if (e.t >= midnight) {
                if (e.bat) {
                    tm x{};
                    localtime_r(&e.t, &x);
                    hours[x.tm_hour] = e.bat;
                }
                for (auto &[id, v] : e.disk) diskDay[id][0] += v[0], diskDay[id][1] += v[1];
            }
            int ago = e.t >= midnight ? 0 : 1 + (int)((midnight - 1 - e.t) / 86400);
            if (ago < 7)
                for (auto &[id, v] : e.net) netDays[id][ago] += v[0] + v[1];
        }
        Json j;
        j.open('{').kv("type", "history").kv("range", range).kn("step", step, 0);
        // `zero`: minutes the recorder was on but the device moved nothing carry no entry.
        auto row = [&](const Row &r, int digits, const Row *on = nullptr) {
            j.open('[');
            for (int i = 0; i < N; i++) {
                int n = on ? (*on)[i].n : r[i].n;
                n ? j.num(r[i].sum / n, digits) : j.null();
            }
            j.close(']');
        };
        j.key("cpu"), row(cpu, 1);
        j.key("mem"), row(mem, 0);
        j.key("npu"), row(npu, 1);
        j.key("gpu").open('{');
        for (auto &[id, r] : gpu) j.key(id), row(r, 1);
        j.close('}');
        for (auto *m : {&disk, &net}) {
            j.key(m == &disk ? "disk" : "net").open('{');
            for (auto &[id, r] : *m) {
                j.key(id).open('[');
                row(r[0], 0, &cpu);
                row(r[1], 0, &cpu);
                j.close(']');
            }
            j.close('}');
        }
        j.key("today").open('{');
        for (auto &[id, v] : diskDay) j.key(id).open('[').num(v[0], 0).num(v[1], 0).close(']');
        j.close('}');
        j.key("week").open('{'); // oldest first, today last
        for (auto &[id, d] : netDays) {
            j.key(id).open('[');
            for (int i = 6; i >= 0; i--) d.count(i) ? j.num(d[i], 0) : j.num(0, 0);
            j.close(']');
        }
        j.close('}');
        j.key("battery").open('[');
        for (auto &h : hours) j.num(h, 0);
        j.close(']');
        j.key("draw").open('{');
        for (auto &[p, a] : draw)
            if (a[0].n >= 10) j.kn(p, a[0].sum / a[0].n);
        j.close('}');
        j.kn("since", all.empty() ? 0.0 : (double)all.front().t, 0);
        j.close('}');
        emit(j);
    }
};

// ── Accessories ─────────────────────────────────────────────────────────────

// How long a Bluetooth headset, mouse or controller lasts. BlueZ says when one connects, its charge
// changes or sound starts to flow to it, and each change becomes a line of `accessories.log`:
//   time|address|flags (c: connected, p: playing)|percent|icon|name
// A connected device also gets one every five minutes, so a gap in the file means nobody was
// looking and is not counted as use. Between two signals the thread sleeps.
struct Accessories {
    static constexpr long BEAT = 300, GAP = BEAT + 90, KEEP = 60 * 86400;
    struct Seen {
        string name, icon;
        bool connected = false, playing = false;
        int percent = -1;
        bool operator==(const Seen &) const = default;
    };
    string file;
    std::thread worker;
    GMainContext *context = nullptr;
    GMainLoop *loop = nullptr;
    GDBusConnection *bus = nullptr;
    std::map<string, Seen> last;
    guint pending = 0, beat = 0;

    static string pathOf(const string &dir) { return dir + "/accessories.log"; }

    void start(const string &dir) {
        if (worker.joinable() || !ROOT.empty()) return;
        file = pathOf(dir);
        trimFile();
        context = g_main_context_new();
        loop = g_main_loop_new(context, FALSE);
        worker = std::thread([this] { run(); });
    }
    void stop() {
        if (!worker.joinable()) return;
        // From inside the loop: a quit before it runs would be lost.
        g_main_context_invoke(context, [](gpointer l) -> gboolean { return g_main_loop_quit((GMainLoop *)l), G_SOURCE_REMOVE; }, loop);
        worker.join();
        g_main_loop_unref(loop);
        g_main_context_unref(context);
    }

    void trimFile() {
        struct stat s{};
        if (stat(file.c_str(), &s) || s.st_size < 1 << 20) return;
        string kept;
        long oldest = time(nullptr) - KEEP;
        for (auto &l : split(slurp(file), '\n'))
            if (atol(l.c_str()) >= oldest) kept += l + "\n";
        string next = file + ".new";
        int fd = open(next.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
        if (fd < 0) return;
        bool ok = write(fd, kept.data(), kept.size()) == (ssize_t)kept.size();
        close(fd);
        ok ? rename(next.c_str(), file.c_str()) : unlink(next.c_str());
    }

    void run() {
        g_main_context_push_thread_default(context);
        bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr);
        if (bus) {
            auto changed = [](GDBusConnection *, const char *, const char *, const char *, const char *, GVariant *args, gpointer me) {
                GVariant *props = g_variant_get_child_value(args, 1), *lost = g_variant_get_child_value(args, 2);
                bool ours = g_variant_n_children(lost) > 0;
                for (const char *k : {"Connected", "Percentage", "State", "Alias"}) // not the signal strength of a scan
                    if (GVariant *v = g_variant_lookup_value(props, k, nullptr)) ours = true, g_variant_unref(v);
                g_variant_unref(props), g_variant_unref(lost);
                if (ours) ((Accessories *)me)->soon();
            };
            auto moved = [](GDBusConnection *, const char *, const char *, const char *, const char *, GVariant *, gpointer me) { ((Accessories *)me)->soon(); };
            for (const char *i : {"org.bluez.Device1", "org.bluez.Battery1", "org.bluez.MediaTransport1"})
                g_dbus_connection_signal_subscribe(bus, "org.bluez", "org.freedesktop.DBus.Properties", "PropertiesChanged", nullptr, i, G_DBUS_SIGNAL_FLAGS_NONE, changed, this, nullptr);
            for (const char *s : {"InterfacesAdded", "InterfacesRemoved"})
                g_dbus_connection_signal_subscribe(bus, "org.bluez", "org.freedesktop.DBus.ObjectManager", s, nullptr, nullptr, G_DBUS_SIGNAL_FLAGS_NONE, moved, this, nullptr);
            // The daemon itself coming and going.
            g_dbus_connection_signal_subscribe(bus, "org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", nullptr, "org.bluez", G_DBUS_SIGNAL_FLAGS_NONE, moved, this, nullptr);
            scan();
            g_main_loop_run(loop);
            for (auto &[a, d] : last) // closing time: what comes next is not known
                if (d.connected) put(a, d);
            g_object_unref(bus);
        }
        g_main_context_pop_thread_default(context);
    }

    guint after(int ms, GSourceFunc f) {
        GSource *s = ms >= 10000 ? g_timeout_source_new_seconds(ms / 1000) : g_timeout_source_new(ms);
        g_source_set_callback(s, f, this, nullptr);
        guint id = g_source_attach(s, context);
        g_source_unref(s);
        return id;
    }
    // A headset connects in a dozen signals: one look after the last of them.
    void soon() {
        if (pending) return;
        pending = after(400, [](gpointer me) -> gboolean {
            ((Accessories *)me)->pending = 0;
            ((Accessories *)me)->scan();
            return G_SOURCE_REMOVE;
        });
    }

    void put(const string &address, const Seen &d) {
        string name = d.name;
        for (char &c : name) if (c == '|' || (unsigned char)c < ' ') c = ' ';
        string l = std::to_string(time(nullptr)) + "|" + address + "|" + (d.connected ? "c" : "") + (d.playing ? "p" : "") + "|" + (d.percent < 0 ? "" : std::to_string(d.percent)) + "|" + d.icon + "|" + name + "\n";
        int fd = open(file.c_str(), O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
        if (fd < 0) return;
        if (write(fd, l.data(), l.size()) < 0) perror("sysmon: accessories");
        close(fd);
    }

    void scan() {
        std::map<string, Seen> now; // by address
        std::map<string, string> address; // by object path
        vector<string> playing;
        GVariant *r = g_dbus_connection_call_sync(bus, "org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", nullptr, G_VARIANT_TYPE("(a{oa{sa{sv}}})"),
                                                  G_DBUS_CALL_FLAGS_NO_AUTO_START, 3000, nullptr, nullptr);
        if (r) {
            GVariantIter *objects, *ifaces;
            const char *path, *iface;
            GVariant *p;
            std::map<string, int> level;
            g_variant_get(r, "(a{oa{sa{sv}}})", &objects);
            while (g_variant_iter_loop(objects, "{&oa{sa{sv}}}", &path, &ifaces))
                while (g_variant_iter_loop(ifaces, "{&s@a{sv}}", &iface, &p)) {
                    if (!strcmp(iface, "org.bluez.Device1")) {
                        const char *a = "", *name = "", *icon = "";
                        gboolean on = 0;
                        g_variant_lookup(p, "Address", "&s", &a);
                        g_variant_lookup(p, "Alias", "&s", &name);
                        g_variant_lookup(p, "Icon", "&s", &icon);
                        g_variant_lookup(p, "Connected", "b", &on);
                        address[path] = a;
                        now[a] = Seen{name, icon, (bool)on, false, -1};
                    } else if (!strcmp(iface, "org.bluez.Battery1")) {
                        guchar x = 0;
                        if (g_variant_lookup(p, "Percentage", "y", &x)) level[path] = x;
                    } else if (!strcmp(iface, "org.bluez.MediaTransport1")) {
                        const char *state = "", *device = "";
                        g_variant_lookup(p, "State", "&s", &state);
                        g_variant_lookup(p, "Device", "&o", &device);
                        if (!strcmp(state, "active")) playing.push_back(device);
                    }
                }
            g_variant_iter_free(objects);
            g_variant_unref(r);
            for (auto &[o, x] : level) if (address.count(o)) now[address[o]].percent = x;
            for (auto &o : playing) if (address.count(o)) now[address[o]].playing = now[address[o]].connected;
        }
        for (auto &[a, was] : last) // unpaired, or no Bluetooth any more
            if (was.connected && !now.count(a)) now[a] = Seen{was.name, was.icon, false, false, was.percent};
        bool any = false;
        for (auto &[a, d] : now) {
            auto was = last.find(a);
            // A device that has just left has no level any more: the last one stays with it.
            if (!d.connected && was != last.end()) d.percent = was->second.percent;
            any |= d.connected;
            if (was == last.end() ? d.connected : !(was->second == d) && (d.connected || was->second.connected)) put(a, d);
        }
        last = std::move(now);
        if (any && !beat)
            beat = after(BEAT * 1000, [](gpointer me) -> gboolean {
                auto *self = (Accessories *)me;
                bool any = false;
                for (auto &[a, d] : self->last)
                    if (d.connected) any = true, self->put(a, d);
                if (!any) self->beat = 0;
                return any ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
            });
    }

    // From one charge to the next: what it was used for, and how much of it that took.
    struct Cycle {
        long since = 0, until = 0;
        int from = -1, low = -1;
        double connected = 0, played = 0;
    };
    static void answer(const string &dir) {
        struct Dev {
            Seen d;
            long t = 0, first = 0;
            vector<Cycle> cycles;
            std::array<int, 24> hours;
            std::map<int, std::array<double, 2>> days; // days ago → played, connected
        };
        std::map<string, Dev> devs;
        long now = time(nullptr);
        tm lt{};
        time_t clock = now;
        localtime_r(&clock, &lt);
        // Midnights by date, so a day with a clock change stays one day.
        std::array<long, 8> midnight;
        for (int i = 0; i < 8; i++) {
            tm m = lt;
            m.tm_mday -= i;
            m.tm_hour = m.tm_min = m.tm_sec = 0;
            m.tm_isdst = -1;
            midnight[i] = mktime(&m);
        }
        auto spend = [&](Dev &v, long to) {
            if (!v.d.connected || to <= v.t || to - v.t > GAP) return;
            if (!v.cycles.empty()) {
                Cycle &c = v.cycles.back();
                c.connected += to - v.t, c.until = to;
                if (v.d.playing) c.played += to - v.t;
            }
            for (int i = 0; i < 7; i++) {
                long a = std::max(v.t, midnight[i]), b = i ? std::min(to, midnight[i - 1]) : to;
                if (b <= a) continue;
                v.days[i][1] += b - a;
                if (v.d.playing) v.days[i][0] += b - a;
            }
            if (v.d.percent >= 0)
                for (long t = std::max(v.t, midnight[0]); t <= to; t += 60) {
                    time_t x = t;
                    tm h{};
                    localtime_r(&x, &h);
                    v.hours[h.tm_hour] = v.d.percent;
                }
        };
        for (auto &l : split(slurp(pathOf(dir)), '\n')) {
            vector<string> f(1);
            for (char c : l)
                if (c == '|') f.emplace_back();
                else f.back() += c;
            long t = atol(f[0].c_str());
            if (f.size() < 6 || t < now - KEEP || t > now + 60) continue;
            auto [it, fresh] = devs.try_emplace(f[1]);
            Dev &v = it->second;
            if (fresh) v.first = t, v.hours.fill(-1);
            if (t < v.t) continue;
            spend(v, t);
            int was = v.d.percent;
            v.d = Seen{f[5], f[4], f[2].find('c') != string::npos, f[2].find('p') != string::npos, f[3].empty() ? was : atoi(f[3].c_str())};
            v.t = t;
            int x = v.d.percent;
            if (x < 0) continue;
            if (v.cycles.empty()) {
                v.cycles.push_back({t, t, x, x});
                continue;
            }
            Cycle &c = v.cycles.back();
            int rise = x - c.low;
            if (rise >= 8 || (rise >= 3 && x >= 99)) {
                // Still on the charger: the same charge, a little fuller.
                if (c.low == c.from && c.connected < 900) c = {t, t, x, x};
                else v.cycles.push_back({t, t, x, x});
            } else if (rise > 0 && c.low == c.from) c.from = c.low = x;
            else c.low = std::min(c.low, x);
        }
        Json j;
        j.open('{').kv("type", "accessories").key("list").open('[');
        for (auto &[a, v] : devs) {
            spend(v, now);
            bool here = v.d.connected && now - v.t <= GAP;
            j.open('{').kv("id", a).kv("name", v.d.name).kv("icon", v.d.icon).kb("connected", here).kb("playing", here && v.d.playing).kn("since", v.first, 0);
            v.d.percent < 0 ? j.key("percent").null() : j.kn("percent", v.d.percent, 0);
            j.key("hours").open('[');
            for (int h : v.hours) h < 0 ? j.null() : j.num(h, 0);
            j.close(']').key("days").open('['); // oldest first, today last
            for (int i = 6; i >= 0; i--) j.open('[').num(v.days[i][0], 0).num(v.days[i][1], 0).close(']');
            j.close(']').key("cycles").open('['); // the present one last
            double used = 0, time = 0;
            for (auto &c : v.cycles) used += c.from - c.low, time += c.from > c.low ? c.connected : 0;
            for (size_t i = v.cycles.size() > 8 ? v.cycles.size() - 8 : 0; i < v.cycles.size(); i++) {
                Cycle &c = v.cycles[i];
                j.open('{').kn("since", c.since, 0).kn("until", c.until, 0).kn("from", c.from, 0).kn("to", c.low, 0).kn("connected", c.connected, 0).kn("played", c.played, 0).close('}');
            }
            j.close(']');
            // A whole charge, from every percent spent so far. Levels come in steps of ten: less says nothing.
            if (used >= 10 && time > 0) j.kn("life", time / used * 100, 0).kn("left", time / used * std::max(0, v.d.percent), 0);
            else j.key("life").null().key("left").null();
            j.close('}');
        }
        j.close(']').close('}');
        emit(j);
    }
};

// ── Events: hotplug and mounts ──────────────────────────────────────────────

static int ueventSocket() {
    int s = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_KOBJECT_UEVENT);
    if (s < 0) return -1;
    sockaddr_nl a{};
    a.nl_family = AF_NETLINK;
    a.nl_groups = 2; // udev's own messages: by then its database has the new device
    if (bind(s, (sockaddr *)&a, sizeof a)) {
        close(s);
        return -1;
    }
    return s;
}
static bool ueventMatters(int s) {
    char b[8192];
    bool yes = false;
    ssize_t n;
    while ((n = recv(s, b, sizeof b, 0)) > 0) {
        string_view v(b, n);
        for (const char *k : {"SUBSYSTEM=block", "SUBSYSTEM=net", "SUBSYSTEM=power_supply", "SUBSYSTEM=drm", "SUBSYSTEM=accel"})
            if (v.find(k) != string_view::npos) {
                // Batteries and screens report every little change; only coming and going counts.
                if (v.find("ACTION=change") == string_view::npos || v.find("SUBSYSTEM=block") != string_view::npos) yes = true;
            }
    }
    return yes;
}

// ── The two jobs ────────────────────────────────────────────────────────────

struct App {
    Cpu cpu;
    Memory mem;
    Graphics gfx;
    Disks disks;
    Network net;
    Power power;
    Processes procs;
    Slow slow;
    History history;
    Accessories accessories; // written by whoever writes the history
    int interval = 1000;
    bool paused = false, wantProcs = false, wantTree = false, wantNet = true, wantPing = false;
    std::set<int> expanded;
    std::map<uid_t, string> names;

    string userName(uid_t u) {
        auto it = names.find(u);
        if (it != names.end()) return it->second;
        passwd *p = getpwuid(u);
        return names[u] = p ? p->pw_name : std::to_string(u);
    }

    void discover() {
        cpu.discover();
        mem.discover();
        gfx.discover();
        disks.discover();
        net.discover();
        hand();
    }
    void hotplug() {
        gfx.discover();
        disks.discover();
        net.discover();
        hand();
    }
    // Tells the slow thread, and the process scanner, what exists now.
    void hand() {
        procs.npuPci.clear();
        for (auto &n : gfx.npus) {
            string r = realPath(n.dev);
            procs.npuPci.push_back({r.substr(r.rfind('/') + 1), n.id});
        }
        {
            std::lock_guard<std::mutex> g(slow.lock);
            slow.disks.clear(), slow.wifi.clear(), slow.up.clear();
            for (auto &d : disks.disks) slow.disks.push_back(d.id);
            for (auto &n : net.nics) {
                if (n.kind == "wifi") slow.wifi.push_back(n.id);
                if (n.kind != "vpn") slow.up.push_back(n.id);
            }
        }
        slow.refresh();
    }
    void take() {
        std::lock_guard<std::mutex> g(slow.lock);
        for (auto &d : disks.disks) {
            auto v = slow.volumes.find(d.id);
            d.volumes = v == slow.volumes.end() ? vector<Volume>{} : v->second;
            auto s = slow.smart.find(d.id);
            if (s != slow.smart.end()) d.smart = s->second;
        }
        for (auto &n : net.nics) {
            if (auto l = slow.links.find(n.id); l != slow.links.end()) {
                n.ssid = l->second.ssid, n.wifi = l->second.wifi, n.signal = l->second.signal;
                n.speed = l->second.rate, n.mhz = l->second.mhz;
            }
            if (auto l = slow.latency.find(n.id); l != slow.latency.end() && wantPing) n.latency = l->second;
            else n.latency = {};
        }
    }

    void machine() {
        Json j;
        char host[256] = "";
        if (ROOT.empty()) gethostname(host, sizeof host - 1);
        // Without a name of its own the machine borrows its address; the model says more.
        in_addr ip{};
        if (string h = host; h.empty() || startsWith(h, "localhost") || inet_pton(AF_INET, host, &ip) == 1) {
            h = line(P("/etc/hostname"));
            if (h.empty()) h = line(P("/sys/class/dmi/id/product_name"));
            snprintf(host, sizeof host, "%s", h.c_str());
        }
        string os = slurp(P("/etc/os-release"));
        auto osv = [&](const string &k) {
            for (auto &l : split(os, '\n'))
                if (startsWith(l, k + "=")) {
                    string v = l.substr(k.size() + 1);
                    if (v.size() >= 2 && (v[0] == '"' || v[0] == '\'')) v = v.substr(1, v.size() - 2);
                    return v;
                }
            return string();
        };
        static const string virt = ROOT.empty() ? trim(capture({"systemd-detect-virt", "--vm"}, 2000)) : line(P("/virt"));
        bool vm = !virt.empty() && virt != "none";
        int chassis = atoi(line(P("/sys/class/dmi/id/chassis_type")).c_str());
        static const std::set<int> portable{8, 9, 10, 11, 14, 30, 31, 32};
        power.sample();
        string kind = vm ? "vm" : portable.count(chassis) || (!power.bats.empty() && chassis != 3) ? "notebook" : chassis == 17 || chassis == 23 || chassis == 28 ? "server" : "desktop";
        struct statx sx{};
        i64 born = 0;
        if (statx(AT_FDCWD, "/", 0, STATX_BTIME, &sx) == 0 && sx.stx_mask & STATX_BTIME) born = sx.stx_btime.tv_sec;
        double up = strtod(slurp(P("/proc/uptime")).c_str(), nullptr);
        j.open('{').kv("type", "machine").kv("host", host).kv("kind", kind).kv("virt", vm ? virt : "");
        j.kn("boot", time(nullptr) - up, 0);
        born > 0 ? j.kn("installed", (double)born, 0) : j.key("installed").null();
        j.key("os").open('{').kv("name", osv("PRETTY_NAME")).kv("short", osv("NAME")).kv("version", osv("VERSION_ID")).kv("id", osv("ID")).kv("kernel", line(P("/proc/sys/kernel/osrelease"))).close('}');
        j.key("board").open('{').kv("name", line(P("/sys/class/dmi/id/board_name"))).kv("vendor", line(P("/sys/class/dmi/id/board_vendor"))).kv("product", line(P("/sys/class/dmi/id/product_name"))).kv("bios", line(P("/sys/class/dmi/id/bios_version"))).close('}');
        j.key("cpu").open('[');
        for (auto &s : cpu.sockets) {
            j.open('{').kv("id", "cpu" + std::to_string(s.id)).kv("model", s.model).kn("cores", s.cores, 0).kn("threads", (double)s.cpus.size(), 0).kn("maxMhz", s.maxMhz, 0);
            j.key("cpus").open('[');
            for (int c : s.cpus) j.num(c, 0);
            j.close(']').key("groups").open('[');
            for (auto &g : s.groups) {
                j.open('{').kv("kind", g.kind).key("cpus").open('[');
                for (int c : g.cpus) j.num(c, 0);
                j.close(']').close('}');
            }
            j.close(']').close('}');
        }
        j.close(']');
        mem.sample();
        j.key("mem").open('{').kn("total", mem.total, 0).kn("swap", mem.swapTotal, 0).kn("slots", mem.slots, 0).key("modules").open('[');
        for (auto &m : mem.modules) j.open('{').kn("size", m.size, 0).kv("form", m.form).kv("type", m.type).kn("mts", m.mts, 0).kv("locator", m.locator).kv("bank", m.bank).kv("part", m.part).close('}');
        j.close(']').close('}');
        j.key("gpu").open('[');
        for (auto &g : gfx.gpus)
            j.open('{').kv("id", g.id).kv("name", g.name).kv("driver", g.driver).kv("vendor", g.vendor).kb("integrated", g.integrated).kn("maxMhz", g.maxMhz, 0).kn("linkGen", g.linkGen, 0).kn("linkWidth", g.linkWidth, 0).close('}');
        j.close(']').key("npu").open('[');
        for (auto &n : gfx.npus) j.open('{').kv("id", n.id).kv("name", n.name).kv("driver", n.driver).kn("maxMhz", n.maxMhz, 0).close('}');
        j.close(']').key("disk").open('[');
        for (auto &d : disks.disks) {
            j.open('{').kv("id", d.id).kv("model", d.model).kv("kind", d.kind).kn("size", d.size, 0).kb("usb", d.usb).kb("removable", d.removable).kn("rpm", d.rpm, 0);
            j.key("smart").open('{').kb("known", d.smart.known).kb("failing", d.smart.failing).kn("badSectors", d.smart.badSectors, 0).kn("life", d.smart.life, 0).kn("hours", d.smart.hours, 0).close('}');
            j.key("volumes").open('[');
            for (auto &v : d.volumes) j.open('{').kv("mount", v.mount).kv("label", v.label).kv("fs", v.fs).kn("total", v.total, 0).kn("free", v.free, 0).close('}');
            j.close(']').close('}');
        }
        j.close(']').key("net").open('[');
        for (auto &n : net.nics) j.open('{').kv("id", n.id).kv("kind", n.kind).kv("model", n.model).kv("vendor", n.vendor).kv("driver", n.driver).kb("usb", n.usb).kb("virtual", n.virt).kv("mac", n.mac).close('}');
        j.close(']').key("bat").open('[');
        for (auto &b : power.bats) j.open('{').kv("id", b.id).kv("model", b.model).kv("technology", b.technology).kn("energyFull", b.energyFull).kn("energyDesign", b.energyDesign).kn("cycles", b.cycles, 0).kn("limit", b.limit, 0).close('}');
        j.close(']').close('}');
        emit(j);
    }

    void sampleAll() {
        cpu.sample(true);
        mem.sample();
        disks.sample();
        net.sample();
        gfx.pump();
        procs.sample((int)cpu.socketOf.size() ? onlineCpus() : 1, true, wantNet ? &net.nics : nullptr, !gfx.gpus.empty() || !gfx.npus.empty(), gfx.gpus);
        gfx.sample(procs.cards);
        power.sample(false);
        take();
    }
    int onlineCpus() const {
        size_t n = 0;
        for (auto &s : cpu.sockets) n += s.cpus.size();
        return std::max<int>(1, (int)n);
    }

    void pairs(Json &j, const vector<std::pair<int, float>> &v, int digits) {
        j.open('[');
        for (auto &[pid, x] : v) j.open('[').num(pid, 0).num(x, digits).close(']');
        j.close(']');
    }

    void rows(Json &j) {
        // [pid, cpu %, memory, gpu %, disk, net, threads, state, processes]
        auto put = [&](int pid, const std::array<float, METRICS> &v, int threads, char st, int n) {
            j.open('[').num(pid, 0).num(v[CPU]).num(v[MEM], 0).num(v[GPU]).num(v[DISK], 0).num(v[NET], 0).num(threads, 0).str(string(1, st)).num(n, 0).close(']');
        };
        j.key("rows").open('[');
        for (auto &[root, g] : procs.groups) put(root, g.v, g.threads, procs.all[root].state, (int)g.pids.size());
        j.close(']').key("kids").open('{');
        for (int root : expanded)
            if (auto g = procs.groups.find(root); g != procs.groups.end()) {
                j.key(std::to_string(root)).open('[');
                for (int pid : g->second.pids) {
                    auto &p = procs.all[pid];
                    put(pid, p.v, p.threads, p.state, 1);
                }
                j.close(']');
            }
        j.close('}');
        if (wantTree) tree(j);
    }
    // Every process, parents before children: its own numbers, then those of its whole branch.
    // [pid, cpu %, memory, gpu %, disk, net, processes in the branch, cpu %, memory, gpu %, disk, net]
    void tree(Json &j) {
        std::unordered_map<int, vector<int>> below;
        vector<int> order;
        for (auto &[pid, p] : procs.all)
            if (p.ppid != pid && procs.all.count(p.ppid)) below[p.ppid].push_back(pid);
            else order.push_back(pid);
        for (size_t i = 0; i < order.size(); i++)
            if (auto b = below.find(order[i]); b != below.end()) order.insert(order.end(), b->second.begin(), b->second.end());
        struct Branch {
            std::array<float, METRICS> v{};
            float shared = 0;
            int n = 0;
        };
        std::unordered_map<int, Branch> sum;
        for (size_t i = order.size(); i-- > 0;) {
            const Proc &p = procs.all[order[i]];
            Branch &b = sum[p.pid];
            for (int m = 0; m < METRICS; m++) b.v[m] += m == MEM ? p.v[m] - p.shared : p.v[m];
            b.shared = std::max(b.shared, p.shared);
            b.n++;
            if (p.ppid == p.pid || !procs.all.count(p.ppid)) continue;
            Branch mine = b, &up = sum[p.ppid];
            for (int m = 0; m < METRICS; m++) up.v[m] += mine.v[m];
            up.shared = std::max(up.shared, mine.shared);
            up.n += mine.n;
        }
        j.key("tree").open('[');
        for (int pid : order) {
            const Proc &p = procs.all[pid];
            Branch &b = sum[pid];
            b.v[MEM] += b.shared;
            b.v[GPU] = std::min(100.f, b.v[GPU]);
            j.open('[').num(pid, 0);
            auto put = [&](const std::array<float, METRICS> &v) { j.num(v[CPU]).num(v[MEM], 0).num(v[GPU]).num(v[DISK], 0).num(v[NET], 0); };
            put(p.v);
            j.num(b.n, 0);
            put(b.v);
            j.close(']');
        }
        j.close(']');
    }
    void answerRows() { // at once: whoever asked is looking at it
        if (!wantProcs || !cpu.sampled) return;
        Json j;
        j.open('{').kv("type", "rows");
        rows(j);
        j.close('}');
        emit(j);
    }

    void tick() {
        Json j;
        j.s.reserve(1 << 15);
        timespec ts{};
        clock_gettime(CLOCK_REALTIME, &ts);
        j.open('{').kv("type", "tick").kn("t", ts.tv_sec * 1000.0 + ts.tv_nsec / 1000000, 0).kb("ready", cpu.sampled);
        j.kn("uptime", strtod(slurp(P("/proc/uptime")).c_str(), nullptr), 0).kn("count", (double)procs.groups.size(), 0).kn("processes", (double)procs.all.size(), 0);
        j.kn("cpuAll", cpu.usage);
        j.key("cpu").open('[');
        for (auto &s : cpu.sockets) j.open('{').kn("usage", s.usage).kn("temp", s.temp).kn("mhz", s.mhz, 0).close('}');
        j.close(']').key("threads").open('[');
        for (double t : cpu.thread) j.num(t, 0);
        j.close(']');
        j.key("mem").open('{').kn("used", mem.used, 0).kn("cache", mem.cache, 0).kn("available", mem.available, 0).kn("swapUsed", mem.swapUsed, 0).close('}');
        j.key("gpu").open('[');
        for (auto &g : gfx.gpus) {
            j.open('{').kv("id", g.id).kv("state", g.state).kn("usage", g.r.usage).kn("temp", g.r.temp, 0).kn("power", g.r.power).kn("mhz", g.r.mhz, 0).kn("fanRpm", g.r.fanRpm, 0).kn("fanPct", g.r.fanPct, 0);
            j.kn("vramUsed", g.r.vramUsed, 0).kn("vramTotal", g.r.vramTotal, 0).kn("enc", g.r.enc).kn("dec", g.r.dec).kn("video", g.r.video).kn("activeMs", g.activeMs, 0).kn("suspendedMs", g.suspendedMs, 0);
            j.key("top"), pairs(j, procs.top([&](const Proc &p) { auto i = p.gpuBy.find(g.pci); return i == p.gpuBy.end() ? 0.f : i->second; }, 5), 1);
            j.close('}');
        }
        j.close(']').key("npu").open('[');
        for (auto &n : gfx.npus) {
            j.open('{').kv("id", n.id).kv("state", n.state).kn("usage", n.usage).kn("mhz", n.mhz, 0).kn("memory", n.memory, 0).kn("activeMs", n.activeMs, 0).kn("suspendedMs", n.suspendedMs, 0);
            auto c = procs.cards.find("npu:" + n.id);
            auto &who = procs.npuPids["npu:" + n.id];
            j.key("top"), pairs(j, procs.top([&](const Proc &p) { if (!who.count(p.pid)) return 0.f; auto m = c->second.memPid.find(p.pid); return m == c->second.memPid.end() || m->second < 1 ? 1.f : (float)m->second; }, 5), 0);
            j.close('}');
        }
        j.close(']').key("disk").open('[');
        for (auto &d : disks.disks) {
            j.open('{').kv("id", d.id).kn("read", d.read, 0).kn("write", d.write, 0).kn("busy", d.busy).kn("latency", d.latency, 2).kn("temp", d.temp, 0).kn("totalRead", d.totalRead, 0).kn("totalWrite", d.totalWrite, 0);
            j.close('}');
        }
        j.close(']').key("net").open('[');
        for (auto &n : net.nics) {
            j.open('{').kv("id", n.id).kv("state", n.state).kn("rx", n.rx, 0).kn("tx", n.tx, 0).kn("totalRx", n.totalRx, 0).kn("totalTx", n.totalTx, 0).kn("speed", n.speed, 0).kn("signal", n.signal, 0).kn("mhz", n.mhz, 0).kn("latency", n.latency).kv("ssid", n.ssid).kv("wifi", n.wifi).kv("ip", n.ip);
            j.key("top"), pairs(j, procs.top([&](const Proc &p) { auto i = p.netBy.find(n.id); return i == p.netBy.end() ? 0.f : i->second; }, 5), 0);
            j.close('}');
        }
        j.close(']').kb("ac", power.ac).kv("profile", History::profile()).key("bat").open('[');
        for (auto &b : power.bats) j.open('{').kv("id", b.id).kn("percent", b.percent, 0).kv("status", b.status).kn("power", b.power).kn("temp", b.temp, 0).kn("energyNow", b.energyNow).kn("energyFull", b.energyFull).kb("held", b.held).close('}');
        j.close(']');
        j.key("top").open('{');
        j.key("cpu"), pairs(j, procs.top([](const Proc &p) { return p.v[CPU]; }, 8), 1);
        j.key("mem"), pairs(j, procs.topMemory(8), 0);
        j.key("disk"), pairs(j, procs.top([](const Proc &p) { return p.v[DISK]; }, 5), 0);
        j.key("net"), pairs(j, procs.top([](const Proc &p) { return p.v[NET]; }, 5), 0);
        if (cpu.sockets.size() > 1) {
            j.key("socket").open('[');
            for (auto &s : cpu.sockets)
                pairs(j, procs.top([&](const Proc &p) { return p.cpuNo < (int)cpu.socketOf.size() && cpu.socketOf[p.cpuNo] == s.id ? p.v[CPU] : 0.f; }, 5), 1);
            j.close(']');
        }
        j.close('}');
        // Who they are: once per process, so a tick only carries numbers.
        j.key("info").open('[');
        for (auto &[pid, p] : procs.all)
            if (p.fresh) {
                p.fresh = false;
                j.open('[').num(pid, 0).str(p.comm).str(p.exe).str(p.cmd).str(userName(p.uid)).num(p.uid, 0).num(p.ppid, 0).num(p.group, 0).num((double)p.start, 0).boolean(p.kernel).close(']');
            }
        j.close(']').key("gone").open('[');
        for (int pid : procs.goneNow) j.num(pid, 0);
        j.close(']');
        procs.goneNow.clear();
        if (wantProcs) {
            rows(j);
        }
        j.close('}');
        emit(j);
    }

    void detail(int pid) {
        auto it = procs.all.find(pid);
        Json j;
        j.open('{').kv("type", "detail").kn("pid", pid, 0);
        if (it == procs.all.end()) {
            j.kb("gone", true).close('}');
            return emit(j);
        }
        Proc &p = it->second;
        static const long hz = sysconf(_SC_CLK_TCK);
        double up = strtod(slurp(P("/proc/uptime")).c_str(), nullptr);
        auto g = procs.groups.find(p.group);
        j.kb("gone", false).kn("nice", p.nice, 0).kn("threads", g != procs.groups.end() && p.group == pid ? g->second.threads : p.threads, 0).kn("age", up - (double)p.start / hz, 0).kv("cmd", p.cmd.empty() ? "[" + p.comm + "]" : p.cmd);
        j.key("trail").open('{');
        auto t = procs.trails.find(p.group);
        static const char *names[] = {"cpu", "mem", "gpu", "disk", "net"};
        if (t != procs.trails.end())
            for (int m = 0; m < METRICS; m++) {
                j.key(names[m]).open('[');
                for (int i = 0; i < t->second.n; i++) j.num(t->second.v[m][(t->second.at - t->second.n + i + SPAN) % SPAN], m == CPU || m == GPU ? 1 : 0);
                j.close(']');
            }
        j.close('}').close('}');
        emit(j);
    }

    // PID:START pairs, so a number the kernel has handed to another program meanwhile is left alone.
    void act(const string &verb, const string &arg, const string &targets) {
        static const std::map<string, int> signals{{"TERM", SIGTERM}, {"KILL", SIGKILL}, {"STOP", SIGSTOP}, {"CONT", SIGCONT}};
        string error;
        vector<string> refused;
        int done = 0;
        for (auto &t : split(targets, ',')) {
            int pid = 0;
            u64 start = 0;
            if (sscanf(t.c_str(), "%d:%lu", &pid, &start) != 2 || pid <= 1) continue;
            int fd = (int)syscall(SYS_pidfd_open, pid, 0);
            if (fd < 0) continue;
            string s = slurp("/proc/" + std::to_string(pid) + "/stat");
            size_t b = s.rfind(')');
            auto f = b == string::npos ? vector<string>{} : split(s.substr(b + 1), ' ');
            if (f.size() > 19 && strtoull(f[19].c_str(), nullptr, 10) == start) {
                int r = 0;
                if (verb == "signal") {
                    auto g = signals.find(arg);
                    r = g == signals.end() ? -1 : (int)syscall(SYS_pidfd_send_signal, fd, g->second, nullptr, 0);
                } else // on Linux a priority belongs to each thread
                    for (auto &tid : list("/proc/" + std::to_string(pid) + "/task"))
                        if (setpriority(PRIO_PROCESS, atoi(tid.c_str()), atoi(arg.c_str()))) r = -1;
                if (r == 0) done++;
                else if (errno == EPERM || errno == EACCES) refused.push_back(std::to_string(pid)), error = "denied";
                else if (errno != ESRCH) error = strerror(errno);
            }
            close(fd);
        }
        Json j;
        j.open('{').kv("type", "result").kv("action", verb).kv("arg", arg).kb("ok", error.empty()).kv("error", error).kn("done", done, 0).key("refused").open('[');
        for (auto &r : refused) j.num(atoi(r.c_str()), 0);
        j.close(']').close('}');
        emit(j);
    }

    bool command(const string &l) { // false: quit
        auto w = split(l, ' ');
        if (w.empty()) return true;
        string a = w.size() > 1 ? w[1] : "", b = w.size() > 2 ? w[2] : "";
        if (w[0] == "quit") return false;
        if (w[0] == "interval") interval = std::clamp(atoi(a.c_str()), 250, 60000);
        else if (w[0] == "pause") paused = true;
        else if (w[0] == "resume") paused = false;
        else if (w[0] == "want") {
            auto k = split(a, ',');
            auto has = [&](const char *x) { return std::find(k.begin(), k.end(), x) != k.end(); };
            wantProcs = has("procs");
            bool branches = has("tree") && !wantTree;
            wantTree = has("tree");
            wantNet = has("net") || wantProcs;
            bool p = has("ping");
            if (p != wantPing) {
                wantPing = p;
                slow.ping = p;
                if (p) slow.refresh();
            }
            if (wantProcs && !paused && cpu.sampled) tick();
            else if (branches) answerRows();
        } else if (w[0] == "expand") {
            expanded.clear();
            for (auto &x : split(a, ',')) expanded.insert(atoi(x.c_str()));
            answerRows();
        } else if (w[0] == "detail") detail(atoi(a.c_str()));
        else if (w[0] == "history") history.answer(a == "24h" ? "24h" : "1h");
        else if (w[0] == "accessories") Accessories::answer(history.dir);
        else if (w[0] == "signal" || w[0] == "nice") act(w[0], a, b);
        else if (w[0] == "rescan") {
            hotplug();
            machine();
        } else if (w[0] == "eject") {
            vector<Volume> none;
            bool known = false;
            for (auto &d : disks.disks) known |= d.id == a && d.removable;
            if (known)
                std::thread([a] {
                    string e = Slow::eject(a, {});
                    Json j;
                    j.open('{').kv("type", "result").kv("action", "eject").kv("arg", a).kb("ok", e.empty()).kv("error", e).close('}');
                    emit(j);
                }).detach();
        }
        return true;
    }

    void warn(double average) {
        if (average < 90) return;
        Json j;
        j.open('{').kv("type", "alert").kv("kind", "cpu").kn("value", average, 0);
        auto t = procs.top([](const Proc &p) { return p.v[CPU]; }, 1);
        if (!t.empty()) j.kv("who", procs.all[t[0].first].comm);
        j.close('}');
        emit(j);
    }

    int live(int sigFd) {
        if (history.acquire()) accessories.start(history.dir);
        discover();
        slow.start();
        sampleAll();
        machine();
        tick();
        int ue = ueventSocket(), mi = open("/proc/self/mountinfo", O_RDONLY | O_CLOEXEC);
        fcntl(0, F_SETFL, fcntl(0, F_GETFL) | O_NONBLOCK);
        string in;
        // The second reading comes early: until then there is nothing to compare with.
        double next = monotonic() + 0.4, rescan = 0, minute = monotonic();
        int seen = slow.version;
        while (true) {
            double now = monotonic();
            double until = std::min(paused ? now + 60 : next, minute + 60);
            if (rescan > 0) until = std::min(until, rescan);
            pollfd f[4] = {{0, POLLIN, 0}, {sigFd, POLLIN, 0}, {ue, POLLIN, 0}, {mi, POLLPRI, 0}};
            poll(f, 4, std::max(0, (int)std::ceil((until - now) * 1000)));
            if (f[0].revents) {
                char b[4096];
                ssize_t n;
                while ((n = read(0, b, sizeof b)) > 0) in.append(b, n);
                if (n == 0) return 0;
                bool was = paused;
                size_t e;
                while ((e = in.find('\n')) != string::npos) {
                    string l = in.substr(0, e);
                    in.erase(0, e + 1);
                    if (!command(l)) return 0;
                }
                if (was && !paused) next = monotonic();
                next = std::min(next, monotonic() + interval / 1000.0);
            }
            if (f[1].revents) {
                signalfd_siginfo si;
                while (read(sigFd, &si, sizeof si) > 0) {
                    if (si.ssi_signo != SIGUSR1) return 0;
                    history.flush();
                }
            }
            if ((f[2].revents && ueventMatters(ue)) || (f[3].revents & (POLLPRI | POLLERR))) rescan = monotonic() + 0.4;
            now = monotonic();
            if (rescan > 0 && now >= rescan) {
                rescan = 0;
                lseek(mi, 0, SEEK_SET);
                hotplug();
                machine();
            }
            if (now >= minute + 60) {
                minute = now;
                if (history.acquire()) {
                    accessories.start(history.dir);
                    if (paused) sampleAll();
                    if (Num v = history.add(gfx, disks, net, power, mem)) warn(*v);
                }
            }
            if (!paused && now >= next) {
                next = std::max(next + interval / 1000.0, now + 0.1);
                sampleAll();
                if (int v = slow.version; v != seen) {
                    seen = v;
                    machine();
                }
                tick();
            }
        }
    }

    // Wakes once a minute (and when an accessory says something), reads a few files, and writes to the disk every five.
    int record(int sigFd) {
        while (!history.acquire()) {
            pollfd f{sigFd, POLLIN, 0};
            if (poll(&f, 1, 60000) > 0) {
                signalfd_siginfo si;
                if (read(sigFd, &si, sizeof si) > 0 && si.ssi_signo != SIGUSR1) return 0;
            }
        }
        accessories.start(history.dir);
        double devices = 0, next = monotonic();
        while (true) {
            double now = monotonic();
            if (now >= next) {
                next = now + 60;
                if (now >= devices) {
                    devices = now + 600;
                    cpu.discover();
                    gfx.discover();
                    disks.discover();
                    net.discover();
                }
                mem.sample();
                disks.sample();
                net.sample();
                power.sample();
                bool fdinfo = !gfx.npus.empty();
                for (auto &g : gfx.gpus) fdinfo |= g.driver != "nvidia" && g.driver != "amdgpu";
                if (fdinfo) procs.turn = 0, procs.at = 0, procs.sample(onlineCpus(), false, nullptr, true, gfx.gpus);
                gfx.nvOnce();
                gfx.sample(procs.cards);
                Num v = history.add(gfx, disks, net, power, mem);
                if (v && *v >= 90) {
                    procs.sample(onlineCpus(), false, nullptr, false, gfx.gpus);
                    sleep(1);
                    procs.sample(onlineCpus(), false, nullptr, false, gfx.gpus);
                    warn(*v);
                }
            }
            pollfd f{sigFd, POLLIN, 0};
            if (poll(&f, 1, std::max(1, (int)((next - monotonic()) * 1000))) > 0) {
                signalfd_siginfo si;
                if (read(sigFd, &si, sizeof si) <= 0) continue;
                history.flush();
                if (si.ssi_signo != SIGUSR1) return 0;
            }
        }
    }
};

int main(int argc, char **argv) {
    string mode = argc > 1 ? argv[1] : "";
    static App app;
    if (const char *r = getenv("SYSMON_ROOT")) ROOT = r;
    const char *state = getenv("XDG_STATE_HOME"), *home = getenv("HOME");
    app.history.dir = (state && *state ? string(state) : string(home ? home : "/tmp") + "/.local/state") + "/quickshell/user/sysmon";
    for (int i = 2; i + 1 < argc; i += 2) {
        string k = argv[i];
        if (k == "--state") app.history.dir = argv[i + 1];
        else if (k == "--interval") app.interval = std::clamp(atoi(argv[i + 1]), 250, 60000);
    }
    if (mode == "ping") return puts("ok"), 0;
    prctl(PR_SET_PDEATHSIG, SIGTERM); // nobody left to read this
    sigset_t s;
    sigemptyset(&s);
    for (int x : {SIGTERM, SIGINT, SIGHUP, SIGUSR1}) sigaddset(&s, x);
    sigprocmask(SIG_BLOCK, &s, nullptr);
    signal(SIGPIPE, SIG_IGN);
    int fd = signalfd(-1, &s, SFD_CLOEXEC | SFD_NONBLOCK);
    int rc = 2;
    if (mode == "live") rc = app.live(fd);
    else if (mode == "record") rc = app.record(fd);
    else if (mode == "once") {
        app.wantProcs = true;
        app.discover();
        app.slow.start();
        app.sampleAll();
        usleep(700000);
        app.sampleAll();
        app.machine();
        app.tick();
        rc = 0;
    } else
        fprintf(stderr, "usage: sysmon live|record|once|ping [--state DIR] [--interval MS]\n");
    app.history.flush();
    app.accessories.stop();
    app.slow.stop();
    app.gfx.stop();
    return rc;
}
