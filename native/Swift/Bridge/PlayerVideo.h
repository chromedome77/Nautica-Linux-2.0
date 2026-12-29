#pragma once
#include <stdint.h>

int player_gpu_supported(void);
// Borrowed DMA-BUFs. The current GLES context owns texture (960×540 RGBA).
// frame[16] = pts, width, height, BT.709, full range, two {pitch, offset,
// modifier low, modifier high} records in Y, UV order, UV format (0 GR88, 1 RG88), reserved, ticket.
// Only success permits the decoder to recycle this frame.
int player_gpu_video(unsigned int texture, int y_fd, int uv_fd, const uint32_t *frame);
