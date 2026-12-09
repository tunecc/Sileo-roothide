// The iOS SDK ships the libarchive linker stub without its C headers.
// These declarations are the public libarchive 3 streaming tar API.
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

extern "C" {
struct archive;
struct archive_entry;
archive *archive_read_new();
int archive_read_free(archive *);
int archive_read_support_format_tar(archive *);
int archive_read_open(archive *, void *, int (*)(archive *, void *),
                      ssize_t (*)(archive *, void *, const void **), int (*)(archive *, void *));
int archive_read_next_header(archive *, archive_entry **);
ssize_t archive_read_data(archive *, void *, size_t);
const char *archive_error_string(archive *);
const char *archive_entry_pathname(archive_entry *);
const char *archive_entry_hardlink(archive_entry *);
mode_t archive_entry_mode(archive_entry *);
int64_t archive_entry_size(archive_entry *);
int archive_entry_sparse_count(archive_entry *);
}

struct Input {
    size_t remaining;
    std::array<char, 65536> buffer;
};

static ssize_t readChunk(archive *, void *context, const void **data) {
    auto &input = *static_cast<Input *>(context);
    size_t n = fread(input.buffer.data(), 1, std::min(input.remaining + 1, input.buffer.size()), stdin);
    if (ferror(stdin) || n > input.remaining) return -1;
    input.remaining -= n;
    *data = input.buffer.data();
    return static_cast<ssize_t>(n);
}

static std::string normalize(const char *raw) {
    if (!raw || !*raw || *raw == '/') throw std::runtime_error("Unsupported archive entry");
    std::string value(raw), path;
    for (unsigned char c : value)
        if (c < 32 || c == 127) throw std::runtime_error("Unsupported archive entry");
    size_t i = 0;
    while (i < value.size()) {
        auto end = value.find('/', i);
        auto component = value.substr(i, end - i);
        if (component == "..") throw std::runtime_error("Unsupported archive entry");
        if (!component.empty() && component != ".") {
            if (!path.empty()) path += '/';
            path += component;
        }
        if (end == std::string::npos) break;
        i = end + 1;
    }
    return path;
}

static void inspect(const std::string &action) {
    bool fields = action == "fields", payload = action == "data";
    if (!fields && !payload && action != "control") throw std::runtime_error("Unknown operation");
    Input input{(payload ? 512u : 16u) * 1024 * 1024, {}};
    std::unique_ptr<archive, decltype(&archive_read_free)> reader(archive_read_new(), archive_read_free);
    if (!reader) throw std::bad_alloc();
    archive *a = reader.get();
    if (archive_read_support_format_tar(a) || archive_read_open(a, &input, nullptr, readChunk, nullptr))
        throw std::runtime_error("Cannot open tar stream");
    std::set<std::string> paths;
    std::string metadata;
    int64_t total = 0;
    archive_entry *entry;
    int status;
    while ((status = archive_read_next_header(a, &entry)) == 0) {
        auto path = normalize(archive_entry_pathname(entry));
        auto mode = archive_entry_mode(entry);
        auto size = archive_entry_size(entry);
        if (size < 0 || size > 512LL * 1024 * 1024 - total ||
            paths.size() >= 100000 || !paths.insert(path).second ||
            archive_entry_hardlink(entry) || archive_entry_sparse_count(entry) ||
            (mode & 06000) || !(S_ISDIR(mode) || S_ISREG(mode) || (fields && path != "control" && S_ISLNK(mode))) ||
            (payload && (path == "DEBIAN" || path.compare(0, 7, "DEBIAN/") == 0)))
            throw std::runtime_error("Unsupported archive entry: " + path);
        total += size;
        if (fields && path == "control" && S_ISREG(mode)) {
            if (size > 1024 * 1024) throw std::runtime_error("Package metadata exceeds the import limit");
            metadata.resize(size);
            size_t offset = 0;
            while (offset < metadata.size()) {
                ssize_t n = archive_read_data(a, &metadata[offset], metadata.size() - offset);
                if (n <= 0) throw std::runtime_error("Incomplete control file");
                offset += n;
            }
        }
    }
    if (status != 1) throw std::runtime_error(archive_error_string(a) ?: "Invalid tar stream");
    const void *unused;
    ssize_t n;
    while ((n = readChunk(nullptr, &input, &unused)) > 0) {}
    if (n < 0) throw std::runtime_error("Decompressed stream exceeds conversion workspace limits");
    if (fields && (metadata.empty() || fwrite(metadata.data(), 1, metadata.size(), stdout) != metadata.size()))
        throw std::runtime_error("Missing or unreadable control file");
}

int main(int argc, char **argv) {
    try {
        if (argc != 2) throw std::runtime_error("Expected a tar stream operation");
        inspect(argv[1]);
        return 0;
    } catch (const std::exception &error) {
        fprintf(stderr, "%s\n", error.what());
        return 1;
    }
}
