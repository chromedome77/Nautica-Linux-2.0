#include <cstdint>
#include <cstddef>
#include <algorithm>
#include <cstdlib>

extern "C" void player_pcm(const int16_t *input, int16_t *output, size_t count, int volume, uint8_t *levels) {
    if (volume != 100)
        for (size_t i=0; i<count; ++i)
            output[i] = input[i] * volume / 100;
    const auto *pcm = volume == 100 ? input : output;
    const auto step = std::max<size_t>(1, count/48);
    for (size_t i=0; i<std::min<size_t>(48,count); ++i) {
        int peak=0;
        for (size_t j=i*step; j<(i+1)*step; ++j)
            peak = std::max(peak,std::abs(int(pcm[j])));
        levels[i] = peak/327;
    }
}
