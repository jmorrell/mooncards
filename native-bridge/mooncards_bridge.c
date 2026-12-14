#include "mooncards_core.h"
#include "moonbit.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

extern void moonbit_init(void);
extern moonbit_bytes_t mc_call_bytes(moonbit_bytes_t input);

// The minimal iOS runtime shim omits env.c, so provide the random-seed hook
// that MoonBit's generated native code references.
int32_t moonbit_rt_get_random(moonbit_bytes_t buf) {
  int32_t len = Moonbit_array_length(buf);
  if (len <= 0) return 0;
  arc4random_buf(buf, (size_t)len);
  return 0;
}

static pthread_once_t mooncards_once = PTHREAD_ONCE_INIT;

static void mooncards_init_once(void) {
  moonbit_init();
}

void mooncards_init(void) {
  pthread_once(&mooncards_once, mooncards_init_once);
}

char *mooncards_call(const char *utf8_json, size_t len, size_t *out_len) {
  mooncards_init();

  moonbit_bytes_t in_bytes = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0 && utf8_json != NULL) {
    memcpy(in_bytes, utf8_json, len);
  }

  moonbit_bytes_t out_bytes = mc_call_bytes(in_bytes);
  int32_t out_n = Moonbit_array_length(out_bytes);

  char *buf = (char *)malloc((size_t)out_n + 1);
  if (buf != NULL) {
    if (out_n > 0) {
      memcpy(buf, out_bytes, (size_t)out_n);
    }
    buf[out_n] = '\0';
  }

  moonbit_decref(out_bytes);

  if (out_len != NULL) {
    *out_len = (size_t)out_n;
  }
  return buf;
}

void mooncards_free(char *ptr) {
  free(ptr);
}
