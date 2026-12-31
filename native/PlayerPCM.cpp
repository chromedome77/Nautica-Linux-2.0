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

#include <cmath>

// Two complementary splits at 200 Hz and 4 kHz. Keep the history in the
// playback instance, including when bypassed, so edits work mid-block stream.
extern "C" void player_mix(const int16_t *input, int16_t *output, size_t frames, int volume,
                           const int *controls, double *history, uint8_t *meters) {
    const int pan=controls[0];
    const double gain[]={volume*(100-std::max(0,pan))/10000.,volume*(100+std::min(0,pan))/10000.};
    const double bass=std::pow(10.,controls[1]/20.), mid=std::pow(10.,controls[2]/20.), high=std::pow(10.,controls[3]/20.);
    const double lo=1-std::exp(-6.283185307179586*200/48000), hi=1-std::exp(-6.283185307179586*4000/48000);
    int peak[2]={};
    for(size_t i=0;i<2*frames;++i) {
        const auto ch=i%2;
        const int x=input[i];
        auto &low=history[ch], &below=history[2+ch];
        low+=lo*(x-low);
        below+=hi*(x-below);
        const double sample=high*x+(mid-high)*below+(bass-mid)*low;
        const int y=pan==0 && bass==1 && mid==1 && high==1 ? x*volume/100 :
            static_cast<int>(std::clamp(gain[ch]*sample,-32768.,32767.));
        output[i]=y;
        peak[ch]=std::max(peak[ch],std::abs(y));
    }
    for(int i=0;i<2;++i) meters[i]=peak[i]/327;
    player_pcm(output,nullptr,2*frames,100,meters+2);
}
