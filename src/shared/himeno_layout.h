#ifndef HIMENO_LAYOUT_H
#define HIMENO_LAYOUT_H

#include <stddef.h>

#define HIMENO_BUFFER_ALIGNMENT_FLOATS 16u

typedef enum {
  HIMENO_BUFFER_P = 0,
  HIMENO_BUFFER_BND = 1,
  HIMENO_BUFFER_WRK1 = 2,
  HIMENO_BUFFER_WRK2 = 3,
  HIMENO_BUFFER_A = 4,
  HIMENO_BUFFER_B = 5,
  HIMENO_BUFFER_C = 6,
  HIMENO_BUFFER_COUNT = 7
} HimenoBufferRole;

typedef struct {
  int mimax;
  int mjmax;
  int mkmax;
  int imax;
  int jmax;
  int kmax;
} HimenoDims;

typedef struct {
  size_t offset_floats;
  size_t float_count;
} HimenoBufferSpan;

typedef struct {
  HimenoDims dims;
  HimenoBufferSpan buffers[HIMENO_BUFFER_COUNT];
  size_t state_floats;
  size_t coeff_floats;
  size_t total_floats;
} HimenoLayout;

typedef struct {
  HimenoLayout layout;
  float *storage;
  float *state_storage;
  float *coeff_storage;
  float *buffers[HIMENO_BUFFER_COUNT];
} HimenoProblem;

#endif
