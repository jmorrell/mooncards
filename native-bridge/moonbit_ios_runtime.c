// Minimal Apple/iOS runtime shim for MoonBit native static libraries.
// MoonBit's upstream runtime/env.c includes <sys/random.h>, which is absent from
// iOS/iOS Simulator SDKs. This shim provides the tiny subset needed by our
// strictly Sans-I/O core using standard libc + Apple arc4random_buf.

#include "moonbit.h"
#include <stdio.h>
#include <stdlib.h>

extern void moonbit_allocator_init(void);
extern int32_t moonbit_utf8_encode_from_utf16(
  moonbit_string_t src,
  int32_t src_offset,
  int32_t src_length,
  moonbit_bytes_t dst,
  int32_t dst_offset
);

static void mooncards_write_stdio(FILE *stream, moonbit_string_t str) {
  unsigned char window[1024];
  static const int32_t max_chunk_size = (sizeof(window) - 1) / 3;
  int32_t const len = Moonbit_array_length(str);
  int32_t src_offset = 0;
  for (;;) {
    int32_t const remaining = len - src_offset;
    int32_t consumed = remaining < max_chunk_size ? remaining : max_chunk_size;
    if (consumed > 1) {
      uint16_t const last_char = str[src_offset + consumed - 1];
      if (0xD800 <= last_char && last_char < 0xDC00) consumed -= 1;
    }
    int32_t produced = moonbit_utf8_encode_from_utf16(str, src_offset, consumed, window, 0);
    if (produced < 0) return;
    src_offset += consumed;
    if (src_offset == len) {
      window[produced] = '\n';
      fwrite(window, 1, (size_t)produced + 1, stream);
      break;
    } else {
      fwrite(window, 1, (size_t)produced, stream);
    }
  }
}

MOONBIT_EXPORT void moonbit_println(moonbit_string_t str) {
  mooncards_write_stdio(stdout, str);
}

MOONBIT_EXPORT void moonbit_eprintln(moonbit_string_t str) {
  mooncards_write_stdio(stderr, str);
}

MOONBIT_EXPORT void moonbit_runtime_init(int argc, char **argv) {
  (void)argc;
  (void)argv;
  moonbit_allocator_init();
}

MOONBIT_EXPORT int32_t moonbit_random_fill(
  moonbit_bytes_t buf,
  int32_t offset,
  int32_t len
) {
  if (len <= 0) return 1;
  arc4random_buf(buf + offset, (size_t)len);
  return 1;
}

MOONBIT_EXPORT _Noreturn void moonbit_panic(void) {
  fprintf(stderr, "mooncards_core: fatal MoonBit panic\n");
  abort();
}
