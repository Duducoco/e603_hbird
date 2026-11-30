#pragma once

#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace e603_coverage {
inline std::vector<const uint32_t*> counters;
inline std::ofstream points;
inline bool describe = false;

inline void csv(const std::string& text) {
    points << '"';
    for (char c : text) {
        if (c == '"') points << '"';
        points << c;
    }
    points << '"';
}

inline void describe_point(const char* file, int line, int column, const char* instance,
                           const char* page, const std::string& label, const char* lines,
                           const char* variable = "", const char* from = "",
                           const char* to = "", const char* tag = "") {
    if (*instance == '.') ++instance;
    csv(page); points << ',';
    csv(instance); points << ',';
    csv(file); points << ',' << line << ',' << column << ',';
    csv(lines); points << ',';
    csv(label); points << ',';
    csv(variable); points << ',';
    csv(from); points << ',';
    csv(to); points << ',';
    csv(tag); points << '\n';
}

inline void start() {
    describe = std::getenv("E603_COVERAGE_POINTS") != nullptr;
    if (describe) {
        points.open("points.csv.tmp");
        if (!points) throw std::runtime_error("cannot open coverage point table");
    }
}

inline void finish(const char* build_id) {
    if (describe) {
        points.close();
        if (!points) throw std::runtime_error("cannot write coverage point table");
        return;
    }
    std::ofstream output("counts.bin.tmp", std::ios::binary);
    output.write(build_id, 64);
    const uint32_t size = counters.size();
    if (size != counters.size()) throw std::runtime_error("too many coverage points");
    output.write(reinterpret_cast<const char*>(&size), sizeof(size));
    for (uint32_t id = 0; id < size; ++id) {
        if (counters[id] && *counters[id]) {
            const uint32_t pair[] = {id, *counters[id]};
            output.write(reinterpret_cast<const char*>(pair), sizeof(pair));
        }
    }
    output.close();
    if (!output) throw std::runtime_error("cannot write coverage counts");
}
}  // namespace e603_coverage
