#include "FileNames.h"
#include <algorithm>
#include <climits>
#include <string_view>

// Search the immutable snapshot in recency order. Never join adjacent names or
// retain a Swift buffer. An ASCII byte match is exact only for two ASCII strings.
size_t matching_names(const uint8_t *bytes, size_t size, const FileNameRow *rows, size_t count,
                      const uint8_t *query, size_t length, int *hits, size_t limit, UnicodeMatch unicode) {
    if (!bytes || !rows || !query || !length || !hits || !unicode || count > INT_MAX) return 0;
    const std::string_view term(reinterpret_cast<const char *>(query), length);
    const bool ascii = std::all_of(query, query+length, [](uint8_t c) { return c < 128; });
    size_t n = 0;
    for (size_t i = 0; i < count && n < limit; ++i) {
        const auto &row = rows[i];
        if (row.offset > size || row.length > size-row.offset) continue;
        const auto *start = bytes+row.offset;
        if (ascii && row.ascii) {
            std::string_view name(reinterpret_cast<const char *>(start), row.length);
            if (name.find(term) == std::string_view::npos) continue;
        } else if (!unicode(start, row.length, query, length)) continue;
        hits[n++] = static_cast<int>(i);
    }
    return n;
}
